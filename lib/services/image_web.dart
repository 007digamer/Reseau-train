// Chargement d'une image par adresse web, avec diagnostic précis (V3.2).
//
// Ancien comportement : Image.network avec un errorBuilder muet, donc
// « Image indisponible » pour toute cause (site qui refuse l'agent Dart,
// page web au lieu d'une image, HTTP en clair bloqué, format non pris en
// charge, hors ligne…). Ici : agent navigateur, redirections suivies, type
// vérifié sur les premiers octets, et un message qui nomme la cause.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Échec de chargement : [message] est affiché tel quel à l'utilisateur.
class ErreurImageWeb implements Exception {
  ErreurImageWeb(this.message);
  final String message;
  @override
  String toString() => message;
}

const String kAgentNavigateur =
    'Mozilla/5.0 (Linux; Android 11; SM-T720) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36';
const int kTailleMaxImage = 15 * 1024 * 1024;

/// Formats que Flutter sait afficher (Image.memory).
enum FormatImage { png, jpeg, gif, webp, bmp }

/// Reconnaît le format d'après les premiers octets ; lève [ErreurImageWeb]
/// pour une page web, un SVG ou un format non pris en charge.
FormatImage reconnaitreImage(Uint8List b) {
  bool debut(List<int> m, [int off = 0]) {
    if (b.length < off + m.length) return false;
    for (var i = 0; i < m.length; i++) {
      if (b[off + i] != m[i]) return false;
    }
    return true;
  }

  if (debut([0x89, 0x50, 0x4E, 0x47])) return FormatImage.png;
  if (debut([0xFF, 0xD8, 0xFF])) return FormatImage.jpeg;
  if (debut([0x47, 0x49, 0x46, 0x38])) return FormatImage.gif;
  if (debut([0x52, 0x49, 0x46, 0x46]) && debut([0x57, 0x45, 0x42, 0x50], 8)) return FormatImage.webp;
  if (debut([0x42, 0x4D])) return FormatImage.bmp;
  if (debut([0x66, 0x74, 0x79, 0x70, 0x61, 0x76, 0x69], 4)) {
    throw ErreurImageWeb('Format AVIF non pris en charge : choisis une adresse d\'image PNG, JPEG ou WebP.');
  }
  final t = utf8.decode(b.sublist(0, b.length < 300 ? b.length : 300), allowMalformed: true).trimLeft().toLowerCase();
  if (t.startsWith('<svg') || (t.startsWith('<?xml') && t.contains('<svg'))) {
    throw ErreurImageWeb('Image SVG non prise en charge : utilise une image PNG ou JPEG.');
  }
  if (t.startsWith('<!doctype') || t.startsWith('<html') || t.contains('<head') || t.contains('<body')) {
    throw ErreurImageWeb(
        'Cette adresse mène à une page web, pas à une image. Ouvre l\'image seule, puis copie son adresse (appui long > « copier l\'adresse de l\'image »).');
  }
  throw ErreurImageWeb('Format d\'image inconnu : PNG, JPEG, GIF, WebP ou BMP attendus.');
}

String _messageStatut(int code) {
  if (code == 401 || code == 403) {
    return 'Le site refuse l\'accès à l\'image (erreur $code) : certains sites interdisent l\'affichage depuis une autre application. Télécharge l\'image puis ajoute-la comme fichier.';
  }
  if (code == 404 || code == 410) return 'Image introuvable (erreur $code) : le lien est mort ou incorrect.';
  if (code == 429) return 'Trop de requêtes vers ce site (erreur 429) : réessaie plus tard.';
  if (code >= 500) return 'Le site est en panne (erreur $code).';
  return 'Réponse inattendue du site (erreur $code).';
}

final Map<String, Uint8List> _cache = {};

/// Vide le cache (tests, bouton « Réessayer »).
void viderCacheImagesWeb([Uri? u]) => u == null ? _cache.clear() : _cache.remove('$u');

/// Télécharge [u] (redirections suivies à la main, au plus [maxRedirections]).
/// [fabrique] permet d'injecter un client en test.
Future<Uint8List> chargerImageWeb(Uri u,
    {HttpClient Function()? fabrique,
    Duration delai = const Duration(seconds: 20),
    int maxRedirections = 8}) async {
  final cle = '$u';
  final connu = _cache[cle];
  if (connu != null) return connu;
  if (u.scheme != 'http' && u.scheme != 'https') {
    throw ErreurImageWeb('Adresse non prise en charge : seules http:// et https:// sont acceptées.');
  }
  final client = (fabrique ?? HttpClient.new)()
    ..userAgent = kAgentNavigateur
    ..connectionTimeout = delai
    ..autoUncompress = true;
  try {
    var courante = u;
    for (var n = 0; n <= maxRedirections; n++) {
      final HttpClientRequest req;
      final HttpClientResponse rep;
      try {
        req = await client.getUrl(courante).timeout(delai);
        req.followRedirects = false;
        req.headers
          ..set(HttpHeaders.acceptHeader, 'image/png,image/jpeg,image/webp,image/gif,image/*;q=0.8,*/*;q=0.5')
          ..set(HttpHeaders.acceptLanguageHeader, 'fr,en;q=0.8');
        rep = await req.close().timeout(delai);
      } on TimeoutException {
        throw ErreurImageWeb('Le site ne répond pas (délai dépassé).');
      } on HandshakeException {
        throw ErreurImageWeb('Certificat HTTPS refusé par la tablette (date/heure de la tablette ou site mal configuré).');
      } on TlsException {
        throw ErreurImageWeb('Connexion sécurisée (HTTPS) impossible avec ce site.');
      } on SocketException catch (e) {
        final m = e.message.toLowerCase();
        if (m.contains('cleartext')) {
          throw ErreurImageWeb('Connexion HTTP non chiffrée refusée par Android : utilise une adresse https://.');
        }
        throw ErreurImageWeb('Site inaccessible : vérifie la connexion Internet de la tablette (${e.message}).');
      } on HttpException catch (e) {
        throw ErreurImageWeb('Erreur réseau : ${e.message}.');
      }
      final code = rep.statusCode;
      if (code >= 300 && code < 400) {
        final loc = rep.headers.value(HttpHeaders.locationHeader);
        await rep.drain<void>();
        if (loc == null || loc.isEmpty) throw ErreurImageWeb('Redirection sans destination (erreur $code).');
        courante = courante.resolve(loc);
        continue;
      }
      if (code != 200) {
        await rep.drain<void>();
        throw ErreurImageWeb(_messageStatut(code));
      }
      final tampon = BytesBuilder(copy: false);
      try {
        await for (final morceau in rep.timeout(delai)) {
          tampon.add(morceau);
          if (tampon.length > kTailleMaxImage) {
            throw ErreurImageWeb('Image trop lourde (plus de 15 Mo).');
          }
        }
      } on TimeoutException {
        throw ErreurImageWeb('Téléchargement interrompu (délai dépassé).');
      }
      final octets = tampon.takeBytes();
      if (octets.isEmpty) throw ErreurImageWeb('Le site a répondu sans contenu.');
      reconnaitreImage(octets);
      if (_cache.length >= 40) _cache.remove(_cache.keys.first);
      _cache[cle] = octets;
      return octets;
    }
    throw ErreurImageWeb('Trop de redirections ($maxRedirections).');
  } finally {
    client.close(force: true);
  }
}
