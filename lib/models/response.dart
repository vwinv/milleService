class ResponseData {
  final success;
  final status;
  final data;
  final message;
  final emailNotVerified;
  final errors;

  // ignore: non_constant_typeentifier_names
  ResponseData({
    required this.success,
    required this.data,
    required this.message,
    required this.status,
    required this.emailNotVerified,
    this.errors,
  });
  @override
  String toString() {
    return '{ $success, $data, $message, $status, $emailNotVerified, $errors}';
  }

  // ignore: missing_return

  factory ResponseData.fromJson(dynamic json) {
    if (json is! Map) {
      return ResponseData(
        success: false,
        data: json,
        message: '',
        status: null,
        emailNotVerified: false,
      );
    }
    return ResponseData(
      success: json['success'] ?? false,
      data: json['data'],
      message: readableApiMessage(json),
      status: json["status"],
      emailNotVerified: json["emailNotVerified"],
      errors: json["errors"],
    );
  }

  static Map<String, dynamic> toMap(ResponseData data) => {
    'success': data.success,
    'data': data.data,
    'message': data.message,
    'status': data.status,
  };
}

/// Message affichable. Ignore les statuts techniques du type « OK ».
String readableApiMessage(dynamic json) {
  if (json is! Map) return cleanApiMessage(json);
  final data = json['data'];
  final inner = data is Map ? cleanApiMessage(data['message']) : '';
  if (inner.isNotEmpty) return inner;
  final errors = cleanApiMessage(json['errors']);
  if (errors.isNotEmpty) return errors;
  return cleanApiMessage(json['message']);
}

String cleanApiMessage(dynamic raw) {
  final text = stringifyApiMessage(raw);
  if (text.isEmpty || isGenericApiMessage(text)) return '';
  return text;
}

bool isGenericApiMessage(String text) {
  final value = text.trim().toLowerCase();
  return value == 'ok' ||
      value == 'success' ||
      value == 'created' ||
      value == 'true';
}

String stringifyApiMessage(dynamic raw) {
  if (raw == null) return '';
  if (raw is String) return raw.trim();
  if (raw is List) {
    return raw
        .map(stringifyApiMessage)
        .where((part) => part.isNotEmpty)
        .join('\n');
  }
  if (raw is Map) {
    final nested = stringifyApiMessage(raw['message']);
    if (nested.isNotEmpty) return nested;
    return '';
  }
  return raw.toString().trim();
}
