import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

void main(List<String> args) {
  final listing = jsonDecode(File('listing.json').readAsStringSync());
  void image(String path, int width, int height) {
    final bytes = ByteData.sublistView(File(path).readAsBytesSync());
    if (bytes.getUint32(0) != 0x89504e47 ||
        bytes.getUint32(16) != width ||
        bytes.getUint32(20) != height)
      throw FormatException(path);
  }

  image(listing['logo'], 512, 512);
  image(listing['featureBackground'], 965, 482);
  for (final shot in listing['screenshots']) {
    image(shot['file'], 1280, 920);
  }
  final pending = <String>[];
  for (final field in [
    'homepage',
    'support',
    'privacy',
    'terms',
    'installation',
  ]) {
    final url = Uri.tryParse(listing[field] ?? '');
    if (url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.host.endsWith('.invalid'))
      pending.add(field);
  }
  for (final field in ['publisherContact', 'operator']) {
    if ((listing[field] ?? '').toString().trim().isEmpty) pending.add(field);
  }
  if (listing['verifiedPilot'] != true) pending.add('pilot');
  if (listing['stage'] != 'approved') pending.add('approval');
  print('Images checked. Pending: ${pending.join(", ")}');
  if (args.contains('--release') && pending.isNotEmpty) exitCode = 2;
}
