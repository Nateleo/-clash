import 'dart:convert';

import 'geo_target.dart';

// Native permission stays denied. This provider has no reference to native location methods.
String virtualPositionScript(GeoTarget target) {
  final coordinates = jsonEncode({
    'latitude': target.latitude,
    'longitude': target.longitude,
    'accuracy': 10000,
    'altitude': null,
    'altitudeAccuracy': null,
    'heading': null,
    'speed': null,
  });
  return '''
(() => {
  if (!isSecureContext || !navigator.geolocation) return;
  const policy = document.permissionsPolicy || document.featurePolicy;
  if (!policy || !policy.allowsFeature('geolocation')) return;
  const point = Object.freeze($coordinates);
  const geo = navigator.geolocation;
  const watches = new Map();
  let serial = 0;
  const deliver = (success, id) => {
    if (typeof success !== 'function') throw new TypeError('Expected a callback');
    const timer = setTimeout(() => {
      if (id !== null && !watches.delete(id)) return;
      const timestamp = Date.now();
      const coords = Object.freeze({...point, toJSON:() => ({...point})});
      success(Object.freeze({
        coords, timestamp, toJSON:() => ({coords:{...point}, timestamp})
      }));
    }, 0);
    if (id !== null) watches.set(id, timer);
  };
  Object.defineProperties(geo, {
    getCurrentPosition: {value(success) { deliver(success, null); }},
    watchPosition: {value(success) {
      const id = ++serial;
      deliver(success, id);
      return id;
    }},
    clearWatch: {value(id) {
      if (watches.has(id)) clearTimeout(watches.get(id));
      watches.delete(id);
    }}
  });
})();
''';
}
