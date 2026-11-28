/// An API failure with the server's Arabic message.
/// `status` is 0 when the server could not be reached.
class ApiException implements Exception {
  const ApiException(this.status, this.message, {this.fieldErrors = const {}, this.body});

  final int status;
  final String message;
  final Map<String, List<String>> fieldErrors;
  final Map<String, dynamic>? body;

  static const connection = 'تعذر الاتصال بالخادم، تحقق من الاتصال.';
  static const generic = 'حدث خطأ غير متوقع، حاول مرة أخرى.';

  bool get isNetwork => status == 0;
  bool get isConflict => status == 409;
  bool get isGone => status == 410;
  bool get isNotFound => status == 404;

  /// First error for [field], if any.
  String? fieldError(String field) => fieldErrors[field]?.firstOrNull;

  @override
  String toString() => 'ApiException($status, $message)';
}
