import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'catalog.dart';
import 'customer_api.dart';
import 'customer_pages.dart';
import 'theme/entreprenly_theme.dart';
import 'widgets/brand_components.dart';

void main() => runApp(MyApp());

const _storeName = String.fromEnvironment(
  'STORE_NAME',
  defaultValue: 'Minimarket demo',
);
const _storePhone = String.fromEnvironment('STORE_WHATSAPP');
const _apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://adm-entreprenly-backend.onrender.com',
);
final _validStorePhone = RegExp(r'^[1-9][0-9]{7,14}$');

/// Tamaño común de las fotos del catálogo y del carrito, para que todas las tarjetas se alineen.
const _photoSize = 72.0;

String _soles(int cents) => 'S/ ${(cents / 100).toStringAsFixed(2)}';

String _unitLabel(String unit, int quantity) {
  if (unit == 'kg') return 'kg';
  if (unit == 'unidad') return quantity == 1 ? 'unidad' : 'unidades';
  return unit;
}

const _accents = {
  'á': 'a',
  'à': 'a',
  'ä': 'a',
  'â': 'a',
  'é': 'e',
  'è': 'e',
  'ë': 'e',
  'ê': 'e',
  'í': 'i',
  'ì': 'i',
  'ï': 'i',
  'î': 'i',
  'ó': 'o',
  'ò': 'o',
  'ö': 'o',
  'ô': 'o',
  'ú': 'u',
  'ù': 'u',
  'ü': 'u',
  'û': 'u',
  'ñ': 'n',
};

/// Texto en minúsculas, sin tildes y sin espacios sobrantes, para buscar.
String _normalize(String text) {
  final lower = text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  return lower.split('').map((char) => _accents[char] ?? char).join();
}

class MyApp extends StatelessWidget {
  /// [catalog] permite inyectar otro origen del catálogo (por ejemplo, en pruebas).
  MyApp({super.key, CatalogRepository? catalog, CustomerApi? customerApi})
    : catalog = catalog ?? HttpCatalogRepository(baseUrl: _apiBaseUrl),
      customerApi = customerApi ?? CustomerApi(baseUrl: _apiBaseUrl);

  final CatalogRepository catalog;
  final CustomerApi customerApi;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Entreprenly Compras',
      theme: EntreprenlyTheme.light,
      darkTheme: EntreprenlyTheme.dark,
      themeMode: ThemeMode.system,
      home: _Shop(catalog: catalog, customerApi: customerApi),
    );
  }
}

class _Shop extends StatefulWidget {
  const _Shop({required this.catalog, required this.customerApi});

  final CatalogRepository catalog;
  final CustomerApi customerApi;

  @override
  State<_Shop> createState() => _ShopState();
}

enum _CatalogStatus { loading, ready, error }

class _ShopState extends State<_Shop> {
  final _search = TextEditingController();

  /// Cantidades del carrito por [CatalogProduct.key].
  final Map<String, int> _cart = {};
  List<CatalogProduct> _products = const [];
  _CatalogStatus _status = _CatalogStatus.loading;
  String _error = '';
  _ShopScreen _screen = _ShopScreen.catalog;
  String? _session;
  String? _orderRequestId;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    if (_products.isEmpty) setState(() => _status = _CatalogStatus.loading);
    try {
      final products = await widget.catalog.fetchCatalog();
      if (!mounted) return;
      setState(() {
        _products = products;
        _status = _CatalogStatus.ready;
        // Ajusta el carrito al stock actualizado y quita lo que ya no existe.
        final byKey = {for (final p in products) p.key: p};
        final previousCart = Map.of(_cart);
        _cart.removeWhere((key, _) => byKey[key]?.isAvailable != true);
        for (final entry in _cart.entries.toList()) {
          final product = byKey[entry.key]!;
          if (!product.fits(entry.value)) {
            _cart[entry.key] = product.stock.floor();
          }
        }
        _cart.removeWhere((_, quantity) => quantity <= 0);
        if (previousCart.length != _cart.length ||
            previousCart.entries.any(
              (entry) => _cart[entry.key] != entry.value,
            )) {
          _orderRequestId = null;
        }
      });
    } on CatalogException catch (error) {
      if (!mounted) return;
      if (_products.isNotEmpty) {
        _notify(error.message);
        return;
      }
      setState(() {
        _status = _CatalogStatus.error;
        _error = error.message;
      });
    }
  }

  Map<CatalogProduct, int> get _cartItems {
    final byKey = {for (final p in _products) p.key: p};
    return {
      for (final entry in _cart.entries)
        if (byKey[entry.key] != null) byKey[entry.key]!: entry.value,
    };
  }

  int get _itemCount => _cart.values.fold(0, (sum, quantity) => sum + quantity);

  int get _total => _cartItems.entries.fold(
    0,
    (total, item) => total + item.key.price * item.value,
  );

  void _showScreen(_ShopScreen screen) {
    if (screen == _screen) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _screen = screen);
  }

  void _showCatalog() => _showScreen(_ShopScreen.catalog);

  void _changeQuantity(CatalogProduct product, int change) {
    if (_sending) return;
    final quantity = (_cart[product.key] ?? 0) + change;
    if (quantity < 0 || !product.fits(quantity)) return;

    setState(() {
      _orderRequestId = null;
      if (quantity == 0) {
        _cart.remove(product.key);
      } else {
        _cart[product.key] = quantity;
      }
    });
  }

  Future<void> _reviewOrder() async {
    final message = [
      'Hola, quisiera pedir lo siguiente:',
      '',
      for (final item in _cartItems.entries)
        '- ${item.value} ${_unitLabel(item.key.unit, item.value)} de ${item.key.name}',
      '',
      'Total estimado: ${_soles(_total)}.',
      '¿Me confirman disponibilidad y precio, por favor?',
    ].join('\n');
    final hasStorePhone = _validStorePhone.hasMatch(_storePhone);
    final action = await showDialog<_OrderAction>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revisa tu pedido'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(message),
            if (hasStorePhone) ...[
              const SizedBox(height: 16),
              const Text(
                'Envía el mensaje desde WhatsApp para consultar con la tienda.',
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Volver'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, _OrderAction.copy),
            child: const Text('Copiar pedido'),
          ),
          if (hasStorePhone)
            FilledButton(
              onPressed: () => Navigator.pop(context, _OrderAction.open),
              child: const Text('Abrir WhatsApp'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _OrderAction.send),
            child: const Text('Enviar pedido'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;

    if (action == _OrderAction.send) {
      await _submitOrder();
      return;
    }

    if (action == _OrderAction.copy) {
      await Clipboard.setData(ClipboardData(text: message));
      _notify('Pedido copiado.');
      return;
    }

    final url = Uri.https('wa.me', '/$_storePhone', {'text': message});
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) {
        _finishOrder();
        return;
      }
    } on PlatformException {
      // The system may not have an app that handles the link.
    }
    _notify('No se pudo abrir WhatsApp. Puedes copiar el pedido.');
  }

  /// The order already went to WhatsApp, so the cart starts over.
  void _finishOrder() {
    if (!mounted) return;
    setState(() {
      _cart.clear();
      _orderRequestId = null;
      _screen = _ShopScreen.catalog;
    });
    _notify('Pedido enviado a WhatsApp. Tu carrito quedó vacío.');
  }

  Future<String?> _signIn() async {
    final token = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => CustomerAccountPage(api: widget.customerApi),
      ),
    );
    if (!mounted || token == null) return null;
    setState(() => _session = token);
    return token;
  }

  Future<void> _openOrders() async {
    final token = _session ?? await _signIn();
    if (!mounted || token == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            CustomerOrdersPage(api: widget.customerApi, token: token),
      ),
    );
  }

  Future<void> _submitOrder() async {
    if (_sending) return;
    final token = _session ?? await _signIn();
    if (!mounted || token == null || _cart.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final order = await widget.customerApi.submit(
        token,
        _orderRequestId ??= newOrderRequestId(),
        _cartItems,
      );
      if (!mounted) return;
      setState(() {
        _cart.clear();
        _orderRequestId = null;
      });
      _notify('Pedido ${order.number} enviado.');
      await _openOrders();
    } on CustomerApiException catch (error) {
      _notify(error.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final isCatalog = _screen == _ShopScreen.catalog;
    final count = _itemCount;
    final countLabel = '$count ${count == 1 ? 'ítem' : 'ítems'}';
    return PopScope<Object?>(
      canPop: isCatalog,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !isCatalog) _showCatalog();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_screen.label),
          actions: [
            PopupMenuButton<_CustomerMenu>(
              tooltip: 'Cuenta y pedidos',
              icon: const Icon(Icons.account_circle_outlined),
              enabled: !_sending,
              onSelected: (action) {
                switch (action) {
                  case _CustomerMenu.orders:
                    _openOrders();
                  case _CustomerMenu.terms:
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const CustomerTermsPage(),
                      ),
                    );
                  case _CustomerMenu.account:
                    if (_session == null) {
                      _signIn();
                    } else {
                      setState(() => _session = null);
                    }
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _CustomerMenu.account,
                  child: Text(
                    _session == null ? 'Iniciar sesión' : 'Cerrar sesión',
                  ),
                ),
                const PopupMenuItem(
                  value: _CustomerMenu.orders,
                  child: Text('Mis pedidos'),
                ),
                const PopupMenuItem(
                  value: _CustomerMenu.terms,
                  child: Text(termsTitle),
                ),
              ],
            ),
          ],
          // Keep the 64px toolbar at normal scale and allow large text to grow.
          toolbarHeight:
              BrandMetrics.toolbarHeight +
              (MediaQuery.textScalerOf(context).scale(28) - 28),
          leading: isCatalog
              ? null
              : IconButton(
                  tooltip: 'Volver al catálogo',
                  onPressed: _showCatalog,
                  icon: const BackButtonIcon(),
                ),
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: isCatalog ? _catalog(context) : _basket(context),
            ),
          ),
        ),
        bottomNavigationBar: _ShopNavigation(
          selectedScreen: _screen,
          countLabel: countLabel,
          onSelected: _showScreen,
        ),
      ),
    );
  }

  Widget _catalog(BuildContext context) {
    switch (_status) {
      case _CatalogStatus.loading:
        return const _CatalogMessage(
          key: ValueKey('catalog-loading'),
          icon: null,
          title: 'Cargando catálogo…',
          message: 'La primera carga puede tardar unos segundos.',
        );
      case _CatalogStatus.error:
        return _CatalogMessage(
          key: const ValueKey('catalog-error'),
          icon: Icons.cloud_off_outlined,
          title: 'No pudimos cargar el catálogo',
          message: _error,
          actionLabel: 'Reintentar',
          onAction: _loadCatalog,
        );
      case _CatalogStatus.ready:
        break;
    }

    final rawQuery = _search.text.trim();
    final query = _normalize(rawQuery);
    final matches = _products.where(
      (product) =>
          _normalize(product.name).contains(query) ||
          _normalize(product.brand ?? '').contains(query),
    );
    return RefreshIndicator(
      onRefresh: _loadCatalog,
      child: ListView(
        key: const PageStorageKey(_ShopScreen.catalog),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(BrandMetrics.pagePadding),
        children: [
          Card(
            margin: EdgeInsets.zero,
            color: BrandColors.of(context).highlight,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Catálogo de la tienda',
                    style: Theme.of(context).textTheme.titleMedium!.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _storeName,
                    style: Theme.of(context).textTheme.headlineSmall!.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text('Arma tu carrito y envía tu pedido a la tienda.'),
                ],
              ),
            ),
          ),
          const SizedBox(height: BrandMetrics.pagePadding),
          BrandSearchField(
            controller: _search,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: BrandMetrics.pagePadding),
          if (_products.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('La tienda todavía no publica productos.'),
            )
          else if (matches.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('No encontramos productos para "$rawQuery".'),
            ),
          for (final product in matches) _productCard(product, inCart: false),
        ],
      ),
    );
  }

  Widget _basket(BuildContext context) {
    final items = _cartItems;
    if (items.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.shopping_bag_outlined, size: 48),
              const SizedBox(height: 12),
              Text(
                'Tu carrito está vacío',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _showCatalog,
                  child: const Text('Ver catálogo'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      key: const PageStorageKey(_ShopScreen.cart),
      padding: const EdgeInsets.all(BrandMetrics.pagePadding),
      children: [
        for (final product in items.keys) _productCard(product, inCart: true),
        const SizedBox(height: 16),
        Text(
          'Total estimado',
          style: Theme.of(
            context,
          ).textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700),
        ),
        Text(
          _soles(_total),
          style: Theme.of(
            context,
          ).textTheme.headlineMedium!.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        const Text('La tienda confirma la disponibilidad y el precio final.'),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _sending ? null : _reviewOrder,
          child: Text(
            _sending ? 'Enviando pedido…' : 'Revisar pedido',
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  Widget _productCard(CatalogProduct product, {required bool inCart}) {
    final quantity = _cart[product.key] ?? 0;
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: BrandMetrics.pagePadding),
      child: Padding(
        padding: const EdgeInsets.all(BrandMetrics.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ProductPhoto(product: product),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style: theme.textTheme.titleMedium!.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (product.brand != null)
                        Text(
                          product.brand!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      Text('${_soles(product.price)} / ${product.unit}'),
                      if (!product.isAvailable)
                        Text(
                          'Agotado',
                          style: TextStyle(
                            color: theme.colorScheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        )
                      else
                        Text(
                          'Disponible',
                          style: theme.textTheme.bodyMedium!.copyWith(
                            color: BrandColors.of(context).success,
                          ),
                        ),
                      if (!inCart && product.description != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          product.description!,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (quantity > 0) ...[
                    IconButton(
                      tooltip: 'Quitar ${product.name}',
                      onPressed: () => _changeQuantity(product, -1),
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text(
                      inCart
                          ? '$quantity ${_unitLabel(product.unit, quantity)}'
                          : '$quantity',
                    ),
                  ],
                  IconButton(
                    tooltip: 'Agregar ${product.name}',
                    onPressed: product.fits(quantity + 1)
                        ? () => _changeQuantity(product, 1)
                        : null,
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
            ),
            if (inCart)
              Align(
                alignment: Alignment.centerRight,
                child: Text(_soles(product.price * quantity)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Foto del producto en un cuadrado fijo. Sin foto, o si falla, muestra un ícono.
class _ProductPhoto extends StatelessWidget {
  const _ProductPhoto({required this.product});

  final CatalogProduct product;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: BrandColors.of(context).highlight,
      child: Center(
        child: Icon(
          product.unit == 'kg'
              ? Icons.scale_outlined
              : Icons.inventory_2_outlined,
          color: colors.primary,
        ),
      ),
    );
    final url = product.imageUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox.square(
        dimension: _photoSize,
        child: url == null
            ? placeholder
            : Image.network(
                url,
                fit: BoxFit.cover,
                semanticLabel: 'Foto de ${product.name}',
                webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                loadingBuilder: (context, child, progress) =>
                    progress == null ? child : placeholder,
                errorBuilder: (context, error, stackTrace) => placeholder,
              ),
      ),
    );
  }
}

/// Estado de carga o de error del catálogo, centrado y con acción opcional.
class _CatalogMessage extends StatelessWidget {
  const _CatalogMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  /// Sin ícono se muestra un indicador de progreso.
  final IconData? icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon == null) ...[
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
            ] else
              BrandErrorNotice(icon: icon!, title: title, message: message),
            if (actionLabel != null) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: onAction,
                  child: Text(actionLabel!),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum _ShopScreen {
  catalog('Catálogo', Icons.storefront_outlined, Icons.storefront),
  cart('Carrito', Icons.shopping_cart, Icons.shopping_cart);

  const _ShopScreen(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

class _ShopNavigation extends StatelessWidget {
  const _ShopNavigation({
    required this.selectedScreen,
    required this.countLabel,
    required this.onSelected,
  });

  final _ShopScreen selectedScreen;
  final String countLabel;
  final ValueChanged<_ShopScreen> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surface,
      shape: Border(top: BorderSide(color: colors.outline)),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(8, 6, 8, 6),
        child: Row(
          children: [
            for (final screen in _ShopScreen.values)
              Expanded(
                child: Semantics(
                  selected: screen == selectedScreen,
                  child: TextButton(
                    onPressed: () => onSelected(screen),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      foregroundColor: screen == selectedScreen
                          ? colors.onSurface
                          : colors.onSurfaceVariant,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            color: screen == selectedScreen
                                ? BrandColors.of(context).highlight
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          child: Icon(
                            screen == selectedScreen
                                ? screen.selectedIcon
                                : screen.icon,
                            size: 24,
                          ),
                        ),
                        Text(
                          screen.label,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.labelSmall!.copyWith(
                            color: screen == selectedScreen
                                ? colors.onSurface
                                : colors.onSurfaceVariant,
                            fontWeight: screen == selectedScreen
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                        if (screen == _ShopScreen.cart)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              countLabel,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.labelSmall!.copyWith(
                                color: screen == selectedScreen
                                    ? colors.onSurface
                                    : colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

enum _OrderAction { copy, open, send }

enum _CustomerMenu { account, orders, terms }
