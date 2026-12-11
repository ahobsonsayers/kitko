/// The site's own code for a log, derived from the logbook's numeric id.
///
/// The site's alphabet drops I, L, O and U, as cgeo's converter does. Ids up to
/// 65535 use base 16 directly; larger ids use base 31 with a fixed offset.
String logCodeFor(int logId) {
  if (logId <= 0) return '';
  const alphabet = '0123456789ABCDEFGHJKMNPQRTVWXYZ';
  final low = logId <= 65535;
  final base = low ? 16 : 31;
  var value = low ? logId : logId + 411120;
  var code = '';
  while (value != 0) {
    code = alphabet[value % base] + code;
    value ~/= base;
  }
  return 'GL$code';
}
