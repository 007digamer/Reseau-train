// V5.5 : numérotation des pistes MP3 de la carte SD du lecteur DFPlayer.
// Fichiers « MP3/0001.mp3 », « MP3/0002.mp3 »… dans l'ordre ci-dessous.
import '../model/layout.dart';

class Piste {
  final int numero;
  final String libelle;
  const Piste(this.numero, this.libelle);
  String get fichier => '${numero.toString().padLeft(4, '0')}.mp3';
}

/// 1 : carillon ; puis arrivée et départ de chaque gare ; puis les annonces libres.
List<Piste> pistesCarte(Layout l) {
  final a = l.automatismes;
  final res = <Piste>[const Piste(1, 'Carillon')];
  for (final g in a.gares) {
    res.add(Piste(res.length + 1, '${g.nom} : arrivée'));
    res.add(Piste(res.length + 1, '${g.nom} : départ'));
  }
  for (final x in a.sons.libres) {
    res.add(Piste(res.length + 1, x.nom));
  }
  return res;
}

int pisteCarillon() => 1;

int? pisteGare(Layout l, String gare, {required bool depart}) {
  final i = l.automatismes.gares.indexWhere((g) => g.id == gare);
  return i < 0 ? null : 2 + 2 * i + (depart ? 1 : 0);
}

int? pisteLibre(Layout l, int index) =>
    index < 0 || index >= l.automatismes.sons.libres.length ? null : 2 + 2 * l.automatismes.gares.length + index;
