// V7.1.5 — Prompt à coller dans une IA (au choix) pour créer ses propres rails,
// et lecture de sa réponse. Le format décrit ici est celui de TrackDef.fromJson.

const String kExemplePromptRails = '''
{"rails": [
  {"id": "perso_marque_droit_1", "nom": "Droit 1", "marque": "Marque", "gabarit": "droit", "longueur": 200, "à_vérifier": true},
  {"id": "perso_marque_courbe_1", "nom": "Courbe 1", "marque": "Marque", "gabarit": "courbe", "rayon": 400, "angle": 30, "cote": "gauche", "à_vérifier": true},
  {"id": "perso_marque_aig_g", "nom": "Aiguillage gauche", "marque": "Marque", "gabarit": "aiguillage", "longueur": 220, "rayon": 600, "angle": 20, "cote": "gauche", "coeur": "isolant", "à_vérifier": true}
]}''';

const String kPromptRails = '''
Tu m'aides à ajouter des rails de train miniature à l'application « Réseaux ».
Réponds dans ma langue.

D'abord, demande-moi quels rails ajouter : marque, références, écartement (HO ou HOe) et les cotes que je connais (je peux joindre une photo de catalogue ou de notice). N'invente jamais une cote ni une référence : s'il en manque une, demande-la-moi ou explique comment la mesurer. Si tu la tires d'une source, indique-la dans « source ».

Ensuite, réponds avec un seul bloc de code JSON de cette forme :

$kExemplePromptRails

Champs obligatoires : « id » (unique, commence par « perso_ », lettres sans accent, chiffres et _), « nom », « marque », « gabarit » et les cotes du gabarit. Longueurs et rayons en millimètres, angles en degrés, nombres sans guillemets. Les rayons sont mesurés à l'axe de la voie.

Gabarits et cotes :
- droit : longueur
- butoir : longueur
- courbe : rayon, angle, cote
- aiguillage : longueur (voie droite), rayon et angle (voie déviée), cote
- aiguillage_triple : longueur, rayon, angle
- aiguillage_courbe (deux voies courbes du même côté) : rayon, angle, rayon2, angle2, cote
- croisement (deux voies de même longueur qui se coupent en leur milieu) : longueur, angle
- plaque_tournante : diametre (pont), diametre_fosse, pas (degrés entre deux positions), sorties (liste des positions raccordées, ex. [0, 1, 12])

« cote » vaut "gauche" ou "droite" : le sens dans lequel la voie tourne en partant de l'entrée.

Champs facultatifs : reference, gamme, note, source (textes) ; ecartement ("HO" par défaut, ou "HOe") ; coeur d'aiguillage ("isolant" ou "metal") ; connecteur ("Jouef", "Melchior", "Roco" ou "Universel") ; capteur ("contact" ou "detection") pour un rail de détection ; alimentation (true) pour un rail de raccordement.

Laisse « à_vérifier » à true tant que je n'ai pas mesuré la pièce. Termine en me disant de copier le bloc, puis dans Réseaux : Éditeur du catalogue > Nouveau > Avec une IA, coller et « Ajouter ».
''';

/// Isole le JSON d'une réponse d'IA (texte autour et balises ``` ignorés).
/// Lève FormatException si aucun objet n'est trouvé.
String extraireJson(String reponse) {
  final debut = reponse.indexOf('{');
  final fin = reponse.lastIndexOf('}');
  if (debut < 0 || fin < debut) {
    throw const FormatException('aucun bloc JSON trouvé dans la réponse');
  }
  return reponse.substring(debut, fin + 1);
}
