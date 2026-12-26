import '../../../data/datasources/enterprise_models.dart';

final _upiId = RegExp(r'^[A-Za-z0-9._-]{2,64}@[A-Za-z][A-Za-z0-9]{1,31}$');

/// A UPI ID such as `clinic@okaxis`. firestore.rules checks the same shape.
bool isUpiId(String value) => _upiId.hasMatch(value.trim());

/// The address in a UPI QR: the clinic, the unpaid amount and the bill
/// number. No patient name or treatment, since the bank's app shows it.
/// Null when there is nothing to pay or the clinic has no UPI ID.
String? upiLink(ClinicProfile clinic, ClinicInvoice invoice) {
  if (!isUpiId(clinic.upiId) ||
      clinic.currency != 'INR' ||
      invoice.isCancelled ||
      invoice.balance < 1) {
    return null;
  }
  final number = invoice.id.length > 8
      ? invoice.id.substring(0, 8)
      : invoice.id;
  final fields = {
    'pa': clinic.upiId.trim(),
    'pn': clinic.name.trim(),
    'am': invoice.balance.toStringAsFixed(2),
    'cu': 'INR',
    if (number.isNotEmpty) 'tn': 'Bill ${number.toUpperCase()}',
  };
  // Spaces must be %20: some UPI apps show the + of a form encoding.
  return 'upi://pay?${[for (final e in fields.entries) '${e.key}=${e.key == 'pa' ? e.value : Uri.encodeComponent(e.value)}'].join('&')}';
}
