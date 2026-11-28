import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'catalog.dart';

const customerTermsVersion = '1';

class CustomerApi {
  CustomerApi({required this.baseUrl, this.client});

  final String baseUrl;
  final http.Client? client;

  Future<void> register(String email, String password) async {
    await _request(
      'POST',
      '/authentication/customer-sign-up',
      body: {
        'email': email,
        'password': password,
        'termsVersion': customerTermsVersion,
      },
    );
  }

  Future<String> signIn(String email, String password) async {
    final response =
        await _request(
              'POST',
              '/authentication/customer-sign-in',
              body: {'email': email, 'password': password},
            )
            as Map<String, dynamic>;
    return response['token'] as String;
  }

  Future<CustomerOrder> submit(
    String token,
    String requestId,
    Map<CatalogProduct, int> cart,
  ) async {
    final response = await _request(
      'POST',
      '/customer-orders',
      token: token,
      body: {
        'requestId': requestId,
        'items': [
          for (final entry in cart.entries)
            {
              'id': entry.key.id,
              'productType': entry.key.type,
              'quantity': entry.value,
            },
        ],
      },
    );
    return CustomerOrder.fromJson(response as Map<String, dynamic>);
  }

  Future<List<CustomerOrder>> orders(String token) async {
    final response =
        await _request('GET', '/customer-orders', token: token)
            as List<dynamic>;
    return response
        .map((item) => CustomerOrder.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<Object?> _request(
    String method,
    String path, {
    String? token,
    Map<String, Object?>? body,
  }) async {
    final headers = {
      if (token != null) 'Authorization': 'Bearer $token',
      if (body != null) 'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    final url = Uri.parse(
      '${baseUrl.replaceFirst(RegExp(r'/+$'), '')}/api/v1$path',
    );
    final http.Response response;
    try {
      response =
          await (method == 'GET'
                  ? (client?.get(url, headers: headers) ??
                        http.get(url, headers: headers))
                  : (client?.post(
                          url,
                          headers: headers,
                          body: jsonEncode(body),
                        ) ??
                        http.post(
                          url,
                          headers: headers,
                          body: jsonEncode(body),
                        )))
              .timeout(const Duration(seconds: 30));
    } on Exception {
      throw const CustomerApiException(
        'No pudimos conectar. Intenta de nuevo.',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = switch ((response.statusCode, path)) {
        (409, '/customer-orders') =>
          'Cambió el stock. Vuelve al catálogo y actualízalo.',
        (409, '/authentication/customer-sign-up') =>
          'Este correo ya está registrado.',
        (_, '/authentication/customer-sign-in')
            when response.statusCode < 500 =>
          'Revisa tu correo y contraseña de cliente.',
        (401 || 403, _) => 'Tu sesión venció. Vuelve a iniciar sesión.',
        (400, '/authentication/customer-sign-up') =>
          'Revisa tus datos y los términos aceptados.',
        _ => 'No pudimos completar la solicitud. Intenta de nuevo.',
      };
      throw CustomerApiException(message);
    }

    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const CustomerApiException(
        'La respuesta del servidor no se pudo leer.',
      );
    }
  }
}

class CustomerApiException implements Exception {
  const CustomerApiException(this.message);
  final String message;
}

String newOrderRequestId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

class CustomerOrder {
  CustomerOrder.fromJson(Map<String, dynamic> json)
    : number = json['orderNumber'] as String,
      status = json['status'] as String,
      total = (json['total'] as num).toDouble(),
      createdAt = DateTime.parse(json['createdAt'] as String),
      items = (json['items'] as List)
          .map((item) => '${item['quantity']} × ${item['productName']}')
          .toList();

  final String number;
  final String status;
  final double total;
  final DateTime createdAt;
  final List<String> items;

  String get statusLabel => switch (status) {
    'PENDING' => 'Pendiente de confirmación',
    'CONFIRMED' => 'Confirmado',
    'WAITING_PAYMENT' => 'En espera de pago',
    'CANCELLED' => 'Cancelado',
    'BLOCKED' => 'Bloqueado',
    _ => status,
  };
}
