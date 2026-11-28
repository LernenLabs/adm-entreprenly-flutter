# Entreprenly Compras

Los clientes pueden consultar el catálogo de la tienda, armar un carrito, enviar un pedido y consultar su estado.

Consulta el [roadmap del AV2](ROADMAP.md) para ver el alcance del 30 % y las siguientes entregas.

## Ejecutar la demo

Requiere Flutter con Dart 3.13.7 o posterior en la serie 3.x.

```sh
flutter pub get
flutter run -d chrome
```

Para probar en Android, conecta un dispositivo o inicia un emulador y selecciónalo con `flutter run -d <id>`. Los dispositivos disponibles aparecen con `flutter devices`.

## Catálogo conectado al inventario

El catálogo se carga del inventario de la tienda con `GET /api/v1/public-catalog` (sin login). Por defecto usa el backend desplegado `https://adm-entreprenly-backend.onrender.com`. La primera carga puede tardar mientras el servidor despierta. Para un backend local:

```sh
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8092
```

En el emulador de Android usa `http://10.0.2.2:8092` con una compilación debug. La app muestra estados de carga, error con reintento y catálogo vacío; desliza hacia abajo para actualizar precios y stock.

## Configurar el WhatsApp de la tienda

Arranca la app con el nombre y el número autorizado de la tienda. Usa el número completo con el prefijo del país y solo dígitos. Sustituye `NUMERO_INTERNACIONAL` por ese número.

```sh
flutter run -d chrome --dart-define="STORE_NAME=Mi minimarket" --dart-define=STORE_WHATSAPP=NUMERO_INTERNACIONAL
```

Sin número configurado, el diálogo permite revisar y copiar el mensaje. Con un número válido, también permite abrir WhatsApp con el pedido prellenado. El cliente envía el mensaje desde el chat.

## Registro y pedidos

1. Abre **Cuenta y pedidos**, elige **Iniciar sesión** y luego **Registrarme**. Lee y acepta los términos antes de crear la cuenta. El mismo texto está disponible desde **Cuenta y pedidos**.
2. Agrega productos al carrito, ajusta cantidades y toca **Revisar pedido** → **Enviar pedido**. El servidor revisa precios y stock. El carrito se conserva durante la sesión y se vacía cuando el servidor confirma el envío.
3. Abre **Mis pedidos** para consultar los estados. Usa **Actualizar pedidos** para volver a consultar al servidor.

Para probar el flujo completo, apunta `API_BASE_URL` a una instancia del backend que incluya los endpoints de cliente. Esa instancia debe tener una cuenta de comerciante con el mismo correo que `inventory.public-catalog.owner-email` y acceso a pedidos. El comercio abre el pedido en **Pedidos** del panel Kotlin y elige **Confirmar** o **Cancelar pedido**. La confirmación de una solicitud de la app no registra un cobro.

## Verificación

```sh
flutter analyze
flutter test
flutter build web
flutter build apk --debug
```
