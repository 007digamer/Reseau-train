// Protocole texte entre l'application et la carte (USB série ou Wi-Fi),
// une ligne par message.
//
//   Appli → carte : PING · STOP · AIG <rail> <état> · SEC <section> <%> <A|R>
//                   LUM <composant> <0|1> · REL <composant> <voie> <0|1>
//                   PLQ <rail> <voie> · FEU <feu> <R|O|V> · ETATS
//                   PN <passage> <0|1>   (V5.4 : 1 = fermé)
//                   SON <piste> <volume 0-30>   (V5.5 : lecteur MP3 DFPlayer)
//   Carte → appli : PRET Reseaux 3 · OK · ERR:<texte>
//                   ETAT AIG <rail> <état> · ETAT LUM <composant> <0|1>
//                   ETAT REL <composant> <voie> <0|1>   (boutons physiques)
//                   ETAT DET <ils> <0|1> [ms]           (ILS ; ms : horloge carte)
//                   UID:<hexa> · LIBRE                  (lecteur NFC)
import '../model/trains.dart';

const int kPortWifi = 3333;

String cmdAiguillage(String rail, int etat) => 'AIG $rail $etat';
String cmdSection(String section, int pct, bool avant) =>
    'SEC $section ${pct.clamp(0, 100)} ${avant ? 'A' : 'R'}';
String cmdLumiere(String comp, bool allume) => 'LUM $comp ${allume ? 1 : 0}';
String cmdRelais(String comp, int voie, bool colle) => 'REL $comp $voie ${colle ? 1 : 0}';
String cmdPlaque(String rail, int voie) => 'PLQ $rail $voie';
String cmdFeu(String feu, String couleur) => 'FEU $feu $couleur';
String cmdSon(int piste, int volume) => 'SON $piste ${volume.clamp(0, 30)}';
String cmdPassage(String id, bool ferme) => 'PN $id ${ferme ? 1 : 0}';

enum TypeMessage { pret, ok, erreur, aiguillage, lumiere, relais, detecteur, uid, libre, autre }

class MessageCarte {
  final TypeMessage type;
  final String id; // rail, composant ou UID
  final int voie; // voie de relais
  final int valeur; // état, 0/1
  final String texte;

  /// V5 : instant du passage sur un ILS, horloge de la carte (ms).
  final int? instant;
  const MessageCarte(this.type, {this.id = '', this.voie = 0, this.valeur = 0, this.texte = '', this.instant});
}

MessageCarte lireMessage(String ligne) {
  final l = ligne.trim();
  final m = l.split(RegExp(r'\s+'));
  MessageCarte autre() => MessageCarte(TypeMessage.autre, texte: l);
  if (l.startsWith('PRET')) return MessageCarte(TypeMessage.pret, texte: l);
  if (l == 'OK' || l.startsWith('OK:')) return MessageCarte(TypeMessage.ok, texte: l);
  if (l.startsWith('ERR')) {
    return MessageCarte(TypeMessage.erreur, texte: l.replaceFirst(RegExp(r'^ERR:?\s*'), ''));
  }
  if (l.startsWith('UID:')) {
    final u = normaliserUid(l.substring(4));
    return u.length >= 8 && u.length.isEven ? MessageCarte(TypeMessage.uid, id: u) : autre();
  }
  if (l == 'LIBRE') return const MessageCarte(TypeMessage.libre);
  if (m.length == 5 && m[0] == 'ETAT' && m[1] == 'DET') {
    final v = int.tryParse(m[3]), ms = int.tryParse(m[4]);
    return v == null || ms == null ? autre() : MessageCarte(TypeMessage.detecteur, id: m[2], valeur: v, instant: ms);
  }
  if (m.length >= 4 && m[0] == 'ETAT') {
    final v = int.tryParse(m.last);
    if (v == null) return autre();
    if (m[1] == 'AIG' && m.length == 4) {
      return MessageCarte(TypeMessage.aiguillage, id: m[2], valeur: v);
    }
    if (m[1] == 'DET' && m.length == 4) return MessageCarte(TypeMessage.detecteur, id: m[2], valeur: v);
    if (m[1] == 'LUM' && m.length == 4) return MessageCarte(TypeMessage.lumiere, id: m[2], valeur: v);
    final voie = m.length == 5 ? int.tryParse(m[3]) : null;
    if (m[1] == 'REL' && voie != null) {
      return MessageCarte(TypeMessage.relais, id: m[2], voie: voie, valeur: v);
    }
  }
  return autre();
}
