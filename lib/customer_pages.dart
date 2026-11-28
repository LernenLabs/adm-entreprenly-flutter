import 'dart:convert';

import 'package:flutter/material.dart';

import 'customer_api.dart';

const termsTitle = 'Términos y condiciones';

class CustomerTermsPage extends StatelessWidget {
  const CustomerTermsPage({super.key});

  @override
  Widget build(BuildContext context) {
    const sections = {
      'Tu cuenta':
          'Usa un correo que puedas consultar y protege tu contraseña. Usa tu cuenta para enviar y consultar tus propios pedidos.',
      'Pedidos':
          'Cuando envías un pedido, la tienda recibe la lista de productos y cantidades. Puedes consultar si la tienda lo confirmó en Mis pedidos.',
      'Precio y disponibilidad':
          'El catálogo muestra el precio y el stock disponibles al consultarlo. La tienda revisa la disponibilidad al confirmar el pedido.',
      'Uso del servicio':
          'Usa Entreprenly Compras de forma lícita y respeta las cuentas de otras personas.',
    };
    return Scaffold(
      appBar: AppBar(title: const Text(termsTitle)),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text('Versión $customerTermsVersion'),
          for (final section in sections.entries) ...[
            const SizedBox(height: 20),
            Text(section.key, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(section.value),
          ],
        ],
      ),
    );
  }
}

class CustomerAccountPage extends StatefulWidget {
  const CustomerAccountPage({super.key, required this.api});

  final CustomerApi api;

  @override
  State<CustomerAccountPage> createState() => _CustomerAccountPageState();
}

class _CustomerAccountPageState extends State<CustomerAccountPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _registering = false;
  bool _accepted = false;
  bool _busy = false;
  String? _feedback;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy ||
        !_form.currentState!.validate() ||
        (_registering && !_accepted)) {
      return;
    }
    setState(() {
      _busy = true;
      _feedback = null;
    });
    final email = _email.text.trim().toLowerCase();
    try {
      if (_registering) {
        await widget.api.register(email, _password.text);
        if (!mounted) return;
        setState(() {
          _registering = false;
          _accepted = false;
          _feedback = 'Cuenta creada. Ya puedes iniciar sesión.';
        });
      } else {
        final token = await widget.api.signIn(email, _password.text);
        if (mounted) Navigator.pop(context, token);
      }
    } on CustomerApiException catch (error) {
      if (mounted) setState(() => _feedback = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final action = _registering ? 'Crear cuenta' : 'Iniciar sesión';
    return Scaffold(
      appBar: AppBar(title: Text(action)),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              TextFormField(
                controller: _email,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: 'Correo electrónico',
                ),
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                validator: (value) =>
                    RegExp(
                          r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                        ).hasMatch(value?.trim() ?? '') &&
                        (value?.trim().length ?? 0) <= 120
                    ? null
                    : 'Ingresa un correo válido.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _password,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: 'Contraseña'),
                obscureText: true,
                autofillHints: [
                  _registering
                      ? AutofillHints.newPassword
                      : AutofillHints.password,
                ],
                validator: (value) {
                  final password = value ?? '';
                  if (password.isEmpty) return 'Ingresa tu contraseña.';
                  if (_registering &&
                      (password.runes.length < 8 ||
                          utf8.encode(password).length > 72)) {
                    return 'Usa al menos 8 caracteres y un máximo de 72 bytes.';
                  }
                  return null;
                },
              ),
              if (_registering) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const CustomerTermsPage(),
                      ),
                    ),
                    child: const Text('Leer términos y condiciones'),
                  ),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Acepto los términos y condiciones'),
                  value: _accepted,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _accepted = value ?? false),
                ),
              ],
              if (_feedback != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_feedback!, semanticsLabel: _feedback),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy || (_registering && !_accepted)
                    ? null
                    : _submit,
                child: Text(_busy ? 'Un momento…' : action),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _registering = !_registering;
                        _accepted = false;
                        _feedback = null;
                        _form.currentState?.reset();
                      }),
                child: Text(_registering ? 'Ya tengo cuenta' : 'Registrarme'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CustomerOrdersPage extends StatefulWidget {
  const CustomerOrdersPage({super.key, required this.api, required this.token});

  final CustomerApi api;
  final String token;

  @override
  State<CustomerOrdersPage> createState() => _CustomerOrdersPageState();
}

class _CustomerOrdersPageState extends State<CustomerOrdersPage> {
  late Future<List<CustomerOrder>> _orders = widget.api.orders(widget.token);

  void _refresh() {
    final reload = widget.api.orders(widget.token);
    setState(() {
      _orders = reload;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mis pedidos'),
        actions: [
          IconButton(
            tooltip: 'Actualizar pedidos',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<List<CustomerOrder>>(
          future: _orders,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              final error = snapshot.error;
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    error is CustomerApiException
                        ? error.message
                        : 'No pudimos cargar tus pedidos.',
                  ),
                ),
              );
            }
            final orders = snapshot.data!;
            if (orders.isEmpty) {
              return const Center(child: Text('Aún no tienes pedidos.'));
            }
            final material = MaterialLocalizations.of(context);
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: orders.length,
              itemBuilder: (context, index) {
                final order = orders[index];
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pedido ${order.number}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          material.formatShortDate(order.createdAt.toLocal()),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          order.statusLabel,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        for (final item in order.items) Text(item),
                        Text('Total: S/ ${order.total.toStringAsFixed(2)}'),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
