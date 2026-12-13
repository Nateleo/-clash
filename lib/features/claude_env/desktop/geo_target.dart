import 'dart:io';

class GeoTarget {
  const GeoTarget._({
    required this.city,
    required this.country,
    required this.zone,
    required this.latitude,
    required this.longitude,
    required this.ip,
  });

  final String city;
  final String country;
  final String zone;
  final double latitude;
  final double longitude;
  final String ip;

  static GeoTarget? parse(Object? data, String expectedIp) {
    if (data is! Map || data['success'] == false) return null;
    final ip = data['ip'];
    if (ip is! String ||
        InternetAddress.tryParse(ip) == null ||
        InternetAddress.tryParse(ip) != InternetAddress.tryParse(expectedIp)) {
      return null;
    }
    final info = data['location'] ?? data;
    if (info is! Map) return null;
    final city = info['city'];
    final country = info['country_code'];
    final tz = info['timezone'];
    final zone = tz is Map ? tz['id'] : tz;
    final lat = info['latitude'];
    final lon = info['longitude'];
    if (city is! String ||
        city.trim().isEmpty ||
        city.length > 100 ||
        city.contains(RegExp(r'[\x00-\x1f\u202a-\u202e\u2066-\u2069]')) ||
        country is! String ||
        !RegExp(r'^[A-Z]{2}$').hasMatch(country) ||
        zone is! String ||
        zone.length > 80 ||
        !RegExp(r'^[A-Za-z_]+(?:/[A-Za-z0-9_+-]+){1,2}$').hasMatch(zone) ||
        lat is! num ||
        !lat.isFinite ||
        lat.abs() > 90 ||
        lon is! num ||
        !lon.isFinite ||
        lon.abs() > 180 ||
        (lat == 0 && lon == 0)) {
      return null;
    }
    return GeoTarget._(
      city: city.trim(),
      country: country,
      zone: zone,
      latitude: (lat * 100).round() / 100,
      longitude: (lon * 100).round() / 100,
      ip: expectedIp,
    );
  }
}
