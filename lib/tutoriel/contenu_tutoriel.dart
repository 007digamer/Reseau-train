// V5.7 : contenu des deux tutoriels (en français).
//  - « Prise en main » : pas à pas, pour conduire le circuit (proches, amis).
//  - « Guide complet » : arborescence de chapitres, fenêtre flottante
//    (co-créateur, utilisation avancée).
// Les textes acceptent **gras** (voir `texteRiche` dans tutoriel_widgets.dart).
import '../theme/icones.dart';

// ======================================================================
//  Blocs de contenu
// ======================================================================

enum TypeBloc { paragraphe, puces, etapes, astuce, attention, chemin }

class Bloc {
  const Bloc(this.type, {this.texte = '', this.items = const []});
  final TypeBloc type;
  final String texte;
  final List<String> items;
}

/// Paragraphe.
Bloc par(String t) => Bloc(TypeBloc.paragraphe, texte: t);

/// Liste à puces.
Bloc puces(List<String> l) => Bloc(TypeBloc.puces, items: l);

/// Liste numérotée.
Bloc etapes(List<String> l) => Bloc(TypeBloc.etapes, items: l);

/// Encadré « astuce ».
Bloc astuce(String t) => Bloc(TypeBloc.astuce, texte: t);

/// Encadré « attention ».
Bloc attention(String t) => Bloc(TypeBloc.attention, texte: t);

/// Chemin d'accès dans l'interface (« Où ? »).
Bloc chemin(String t) => Bloc(TypeBloc.chemin, texte: t);

// ======================================================================
//  Tutoriel 1 : prise en main
// ======================================================================

class EtapeBase {
  const EtapeBase({
    required this.titre,
    required this.texte,
    required this.icone,
    this.points = const [],
    this.astuce,
    this.boutons = const [],
  });
  final String titre;
  final String texte;
  final Ic icone;

  /// Instructions numérotées de l'étape.
  final List<String> points;

  /// Conseil encadré.
  final String? astuce;

  /// Boutons à repérer à l'écran : icône + nom.
  final List<(Ic, String)> boutons;
}

const List<EtapeBase> kEtapesBase = [
  EtapeBase(
    titre: 'Bienvenue sur le réseau',
    icone: Ic.train,
    texte: 'En quelques minutes, tu vas savoir faire rouler les trains, changer les aiguillages '
        'et tout arrêter en cas de problème. Il n\'y a rien à construire ni à régler : '
        'le réseau est déjà prêt.',
    points: [
      'Chaque étape se lit en dix secondes : touche « Suivant ».',
      'Tu peux quitter quand tu veux avec la croix, et revenir plus tard.',
    ],
    astuce: 'Tu ne risques rien en suivant ces étapes : on n\'utilise que l\'écran « Simulation », '
        'jamais la « Conception » qui sert à modifier le plan.',
  ),
  EtapeBase(
    titre: 'Ouvrir le réseau',
    icone: Ic.lecture,
    texte: 'Sur l\'écran d\'accueil, la liste montre les réseaux enregistrés.',
    points: [
      'Touche le nom du réseau pour l\'ouvrir.',
      'En haut, touche l\'onglet « Simulation » : c\'est l\'écran de conduite.',
      'Le plan passe en plein écran, sans barre autour.',
    ],
    boutons: [(Ic.lecture, 'Simulation')],
    astuce: 'Au lancement de l\'application, le dernier réseau utilisé s\'ouvre tout seul sur la Simulation.',
  ),
  EtapeBase(
    titre: 'Se repérer à l\'écran',
    icone: Ic.menu,
    texte: 'Le plan montre toutes les voies, vues de dessus. Presque tout se commande '
        'depuis le bouton rond en haut à droite.',
    points: [
      'Glisse un doigt pour déplacer le plan, pince avec deux doigts pour zoomer.',
      'Touche le bouton rond « Menu » (en haut à droite) : une liste s\'ouvre.',
      'Dans cette liste : Pilotage des appareils, Passer en 3D, Mode auto, Lumières, Débogage carte, Quitter le plein écran.',
    ],
    boutons: [(Ic.menu, 'Menu'), (Ic.options, 'Pilotage'), (Ic.cube, '2D / 3D'), (Ic.lecture, 'Mode auto')],
    astuce: 'Pour revenir à la liste des réseaux : Menu › « Quitter le plein écran », '
        'puis la flèche ← en haut à gauche.',
  ),
  EtapeBase(
    titre: 'Brancher la carte',
    icone: Ic.puce,
    texte: 'La carte (Arduino ou ESP32) transmet tes ordres aux vrais rails. '
        'Si elle n\'est pas branchée, l\'écran réagit mais le vrai circuit ne bouge pas.',
    points: [
      'Menu › « Pilotage des appareils ».',
      'En haut du panneau, touche l\'onglet « Carte ».',
      'Choisis « USB » (câble) ou « Wi-Fi ESP32 », puis « Connecter ».',
      'Le point devant le message devient vert quand la liaison est prête. Pour changer de mode, il faut d\'abord « Déconnecter ».',
    ],
    boutons: [(Ic.options, 'Pilotage des appareils')],
    astuce: 'Le réseau est alimenté ? Vérifie le transformateur avant de connecter : '
        'sans courant sur les rails, la carte répond mais les trains restent à l\'arrêt.',
  ),
  EtapeBase(
    titre: 'Faire rouler un train',
    icone: Ic.train,
    texte: 'Dans le panneau « Pilotage », l\'onglet « Conduire » liste les sections : '
        'ce sont les tronçons de voie alimentés séparément.',
    points: [
      'Repère la section où se trouve ton train.',
      'Fais glisser le curseur vers la droite : le pourcentage et la tension (en volts) augmentent, puis le train démarre.',
      'Touche le bouton « Avant ▶ » pour changer le sens : il devient « ◀ Arrière ».',
      'Ramène le curseur à 0 % pour arrêter le train en douceur.',
    ],
    astuce: 'Avance par petits pas : chaque locomotive démarre à une puissance différente, et un train '
        'lent peut avoir besoin d\'un peu plus de courant pour se mettre en route.',
  ),
  EtapeBase(
    titre: 'S\'arrêter en urgence',
    icone: Ic.arret,
    texte: 'Un train déraille, un objet est sur la voie : pas de panique.',
    points: [
      'Dans le panneau « Pilotage », touche le gros bouton rouge « TOUT ARRÊTER ».',
      'Toutes les sections sont coupées immédiatement.',
      'Si le mode auto est en marche, il s\'arrête aussi.',
    ],
    boutons: [(Ic.arret, 'TOUT ARRÊTER')],
    astuce: 'Ce bouton est toujours visible en haut du panneau, quel que soit l\'onglet affiché.',
  ),
  EtapeBase(
    titre: 'Changer un aiguillage',
    icone: Ic.deplacer,
    texte: 'Les aiguillages se commandent directement sur le plan.',
    points: [
      'Appuie longuement (une seconde environ) sur l\'aiguillage.',
      'Un message en bas de l\'écran annonce la nouvelle position, sous la forme « Aiguillage R12 : … ».',
      'Recommence pour revenir à la position précédente.',
    ],
    astuce: 'Le moteur d\'aiguillage ne reçoit qu\'une courte impulsion : inutile de rester appuyé. '
        'Si le message dit « carte non connectée », rien n\'est envoyé aux rails.',
  ),
  EtapeBase(
    titre: 'Choisir une ligne',
    icone: Ic.surlignage,
    texte: 'Quand le réseau a plusieurs lignes, la barre en bas du plan permet de n\'en voir qu\'une.',
    points: [
      'Touche le nom d\'une ligne (pastille colorée) : les autres s\'estompent mais restent commandables.',
      'Touche « Toutes » pour tout réafficher.',
      '« Surlignage : non » supprime les couleurs et les flèches de polarité si tu les trouves gênantes.',
    ],
    boutons: [(Ic.surlignage, 'Surlignage')],
  ),
  EtapeBase(
    titre: 'Lumières, feux et passage à niveau',
    icone: Ic.feu,
    texte: 'Plusieurs décors se commandent d\'un geste.',
    points: [
      'Lumières : Menu › « Lumières » (interrupteur général).',
      'Feu tricolore : touche-le sur le plan pour le forcer au rouge ; touche-le encore pour le rendre automatique.',
      'Passage à niveau : touche-le sur le plan pour l\'ouvrir ou le fermer à la main.',
    ],
    boutons: [(Ic.feu, 'Feu'), (Ic.passage, 'Passage à niveau')],
    astuce: 'Les feux et le passage à niveau fonctionnent aussi seuls, grâce aux détecteurs posés sur les rails.',
  ),
  EtapeBase(
    titre: 'Laisser le réseau tourner seul',
    icone: Ic.lecture,
    texte: 'Le mode auto fait circuler les trains, les arrête en gare, patiente, puis les relance.',
    points: [
      'Menu › « Mode auto ».',
      'Touche « Démarrer le mode auto » (les trains doivent être posés sur le plan).',
      'Les trains roulent, freinent en gare et repartent ; la liste indique l\'état de chacun.',
      'Pour reprendre la main : commande la section du train à la main, ou touche « Arrêter le mode auto ».',
    ],
    boutons: [(Ic.lecture, 'Mode auto')],
    astuce: 'Si l\'appli répond « Aucun train placé sur le plan », demande à celui qui a conçu le réseau '
        'de poser les trains (onglet « Trains »).',
  ),
  EtapeBase(
    titre: 'Voir le réseau en 3D',
    icone: Ic.cube,
    texte: 'Pour le plaisir des yeux, ou pour mieux comprendre ponts, tunnels et pentes.',
    points: [
      'Menu › « Passer en 3D ».',
      'Glisse pour tourner autour du réseau, pince pour zoomer.',
      'L\'appui long sur un aiguillage fonctionne aussi en 3D.',
      'Menu › « Passer en 2D » pour revenir au plan.',
    ],
    boutons: [(Ic.cube, 'Passer en 3D'), (Ic.plan2d, 'Passer en 2D')],
  ),
  EtapeBase(
    titre: 'Si quelque chose ne marche pas',
    icone: Ic.attention,
    texte: 'Les cas les plus fréquents, dans l\'ordre où les vérifier.',
    points: [
      'Rien ne bouge : la carte est-elle connectée (onglet « Carte ») et le réseau alimenté ?',
      'Un train s\'arrête seul : un autre train occupe le canton suivant ; l\'appli le retient volontairement.',
      'Un aiguillage ne change pas : approche-toi d\'un autre aiguillage pour tester, puis demande de l\'aide.',
      'En cas de doute : « TOUT ARRÊTER », puis recommence calmement.',
    ],
    astuce: 'Pour tout comprendre en détail (câblage, trains, NFC, réglages), '
        'ouvre le « Guide complet » depuis l\'écran d\'accueil.',
  ),
];

// ======================================================================
//  Tutoriel 2 : guide complet (arborescence)
// ======================================================================

class Chapitre {
  Chapitre(this.id, this.titre, {this.blocs = const [], this.enfants = const []});
  final String id;
  final String titre;
  final List<Bloc> blocs;
  final List<Chapitre> enfants;

  bool get estFeuille => enfants.isEmpty;
}

/// Liste à plat des chapitres, dans l'ordre de lecture (racines comprises).
List<Chapitre> aplatir(Chapitre racine) => [
      for (final e in racine.enfants) ...[e, ...aplatir(e)],
    ];

/// Cherche un chapitre par identifiant.
Chapitre? trouverChapitre(Chapitre racine, String id) {
  for (final c in aplatir(racine)) {
    if (c.id == id) return c;
  }
  return null;
}

/// Identifiants des ancêtres d'un chapitre (pour déplier l'arbre).
List<String> ancetres(Chapitre racine, String id) {
  List<String>? chercher(Chapitre n, List<String> chemin) {
    for (final e in n.enfants) {
      if (e.id == id) return chemin;
      final r = chercher(e, [...chemin, e.id]);
      if (r != null) return r;
    }
    return null;
  }

  return chercher(racine, const []) ?? const [];
}

final Chapitre kGuide = Chapitre('racine', 'Guide complet', enfants: [
  // --------------------------------------------------------------------
  Chapitre('demarrer', '1. Démarrer', blocs: [
    par('**Réseaux** sert à concevoir, câbler et piloter un réseau de trains miniatures '
        'Jouef HO en courant continu analogique : la **vitesse** d\'un train est la tension '
        'envoyée aux rails, son **sens** est la polarité.'),
    par('L\'application se compose de trois onglets : **Conception** (dessiner le plan), '
        '**Simulation** (piloter, câbler, programmer) et **Trains** (lecteur NFC, fiches, entretien). '
        'Ce guide suit cet ordre.'),
    astuce('Le panneau de gauche de cette fenêtre est l\'arborescence : touche un chapitre pour l\'ouvrir, '
        'une flèche pour déplier ou replier. Les boutons « Précédent » et « Suivant » en bas '
        'parcourent tout le guide dans l\'ordre.'),
  ], enfants: [
    Chapitre('demarrer.accueil', 'L\'écran d\'accueil', blocs: [
      par('L\'écran d\'accueil liste les réseaux enregistrés avec leur nombre de rails et leur date de modification.'),
      puces([
        '**Toucher un réseau** : l\'ouvre sur l\'onglet Conception.',
        '**Nouveau réseau** : demande un nom, puis la table du réseau (forme en C par défaut, rectangles réglables), puis crée le plan.',
        '**Importer** : charge un plan JSON exporté plus tôt (Drive, clé USB…).',
        '**Catalogue** : ouvre l\'éditeur du catalogue des rails.',
        '**Prise en main** et **Guide complet** : ces deux tutoriels.',
        'Icône **contraste** (en haut à droite) : thème clair, sombre ou automatique.',
        'Icône **poubelle** : supprime un réseau, après confirmation.',
      ]),
      par('Une pastille « V… » à côté du nom signale un plan enregistré dans un ancien format : '
          'il est converti automatiquement à l\'ouverture, sans perte.'),
      astuce('Au lancement, l\'application ouvre directement l\'onglet Simulation (plein écran) '
          'du réseau modifié en dernier. Pour revenir à la liste : Quitter le plein écran, puis la flèche ←.'),
    ]),
    Chapitre('demarrer.onglets', 'Onglets et menu ⋮', blocs: [
      par('Une fois un réseau ouvert, la barre du haut contient :'),
      puces([
        '**←** : enregistre et revient à la liste des réseaux.',
        'Le **nom du réseau**, puis les onglets **Conception**, **Simulation**, **Trains**.',
        '**Annuler / Rétablir** (Conception seulement).',
        'Le **menu ⋮** (icône « options »).',
      ]),
      par('Contenu du menu ⋮ :'),
      puces([
        '**Exporter / Importer le plan (JSON)** : sauvegarde ou remplace le plan courant (l\'import est annulable).',
        '**Renommer le réseau**.',
        '**Table du réseau…** : rectangles du support.',
        '**Niveaux…** : altitudes (voir Conception › Niveaux, pentes et ouvrages).',
        '**Interfaces Arduino…** : cartes Uno, Mega ou ESP32 et leur liaison USB ou Wi-Fi.',
        '**Liste des pièces** : nombre de rails par référence et longueur totale.',
        '**Éditeur du catalogue…**',
        '**Fenêtre de débogage** : échanges avec la carte (voir Matériel › Débogage).',
        'Un dernier choix bascule le **thème** clair / sombre / système.',
      ]),
    ]),
    Chapitre('demarrer.sauvegarde', 'Sauvegarde et annulation', blocs: [
      puces([
        '**Sauvegarde automatique** : 2 secondes après chaque modification, et à la sortie du réseau.',
        '**Annuler / Rétablir** : jusqu\'à 50 actions (Ctrl+Z / Ctrl+Y sur PC).',
        '**Export JSON** : le plan complet (rails, câblage, trains, réglages). À faire avant une grosse modification ou pour travailler à deux.',
        'Les **fichiers sons importés** ne sont pas inclus dans l\'export.',
      ]),
      attention('Un import **remplace** le plan courant. L\'action est annulable tant que tu n\'as pas quitté le réseau.'),
    ]),
  ]),

  // --------------------------------------------------------------------
  Chapitre('conception', '2. Conception', blocs: [
    par('L\'onglet **Conception** sert à dessiner le plan : poser les rails, couper et alimenter les sections, '
        'ajouter feux, gares, détecteurs et passages à niveau, définir les altitudes.'),
    par('Disposition : barre d\'outils à gauche, plan au centre, **catalogue** des rails à droite, '
        'panneau **Propriétés** flottant en haut à gauche, barre d\'état en bas.'),
  ], enfants: [
    Chapitre('conception.outils', 'La barre d\'outils', blocs: [
      par('De haut en bas, chaque icône a une info-bulle (maintiens le doigt ou survole-la) :'),
      puces([
        '**Sélection / déplacement** : outil par défaut.',
        '**Déplacer la vue** : glisser = déplacer le plan, pincer ou molette = zoomer.',
        '**Coupure** (ciseaux), **Alimentation** (éclair), **Feu 3 couleurs**, **Gare**, **Détecteur**, **Passage à niveau** : outils de pose.',
        '**Surlignage et polarité** : affiche ou masque couleurs de sections et flèches +/−.',
        '**Sons et annonces** : réglages des sons (voir Simulation › Sons).',
        '**Aimantation** : active ou suspend l\'accrochage des rails (maintenir Alt pour le suspendre sur PC).',
        '**Rotation −15° / +15°**, **Dupliquer**, **Supprimer**.',
        '**Ajuster la vue** et **Aller à…** (centrer sur un rail).',
        '**Niveaux** : choisir le niveau affiché, ou gérer les niveaux.',
        '**Sections**, **Courant (+/−)** et **Avertissements**.',
        '**Catalogue** : affiche ou masque le panneau de droite.',
      ]),
      par('La **barre d\'état** en bas rappelle le nombre de rails, de sections, la longueur totale et le geste possible pour l\'outil actif.'),
    ]),
    Chapitre('conception.rails', 'Poser et assembler des rails', blocs: [
      etapes([
        'Dans le **catalogue** (à droite), filtre par écartement **Tous / HO / HOe** et par marque.',
        '**Touche** une pièce : elle est ajoutée, accrochée à l\'extrémité libre du rail sélectionné. '
            'Ou **glisse-la** sur le plan pour la déposer où tu veux.',
        'Rapproche deux extrémités : l\'**aimantation** (24 dp, 20°) les raccorde. Les extrémités libres sont en rouge.',
        'Tourne avec les boutons ±15° (ou la touche R / Maj+R) ou avec la poignée de rotation.',
      ]),
      par('Sélection :'),
      puces([
        '**Toucher** un rail : le sélectionne.',
        '**Glisser dans le vide** : rectangle de sélection (vers la droite = rails entièrement contenus ; vers la gauche = rails touchés).',
        '**Appui long** : multi-sélection, puis toucher pour ajouter ou retirer ; **Échap** ou « Terminer la multi-sélection » pour finir.',
      ]),
      astuce('Les pastilles **perso** et **modifié** du catalogue marquent les pièces créées ou changées par toi ; '
          'l\'icône règle orange signale des cotes encore à vérifier au réel.'),
    ]),
    Chapitre('conception.proprietes', 'Propriétés d\'un rail', blocs: [
      par('Le panneau **Propriétés** (en haut à gauche) s\'adapte à la sélection.'),
      puces([
        '**Position** : X, Y et angle précis, repère au centre ou à l\'extrémité c0.',
        '**Niveau**, **altitudes** par extrémité (c0, c1…) et **pente** calculée.',
        '**Ouvrage** : aucun, pont ou tunnel.',
        '**Cœur** d\'aiguillage : isolant (plastique, par défaut) ou métal (avertissement si métal).',
        '**Moteur d\'aiguillage** : interface et sortie.',
        '**Position** de l\'aiguillage dans le plan.',
        'Boutons : rotation, retournement, suppression.',
      ]),
      par('Avec plusieurs rails sélectionnés, le panneau agit sur le **groupe** (déplacement, rotation).'),
    ]),
    Chapitre('conception.sections', 'Coupures, alimentations, sections', blocs: [
      par('Une **section** est un tronçon de voie alimenté indépendamment. On la crée en posant des '
          '**coupures** et des **alimentations**.'),
      puces([
        '**Coupure** : outil ciseaux, touche une jonction ou un rail. **Double** (les deux files coupées) par défaut, ou **simple** (une seule file : boucles de retournement).',
        '**Alimentation** : outil éclair, touche une jonction ou un rail. Le panneau indique l\'interface et la sortie (canal du L298N) et la polarité du rail gauche ou droit.',
        '**Sections** (icône palette) : liste, renommage, couleur. Une section non alimentée est grisée.',
        '**Courant (+/−)** : le rail + est en rouge, le rail − en bleu, vus dans le sens du chemin.',
      ]),
      attention('Une boucle de retournement non isolée par des coupures est un **court-circuit** : '
          'l\'appli le signale dans les avertissements.'),
    ]),
    Chapitre('conception.objets', 'Feux, gares, détecteurs, passages', blocs: [
      par('Quatre éléments se posent d\'un toucher sur un rail (glisser pour les déplacer, réglages dans le panneau) :'),
      puces([
        '**Feu 3 couleurs** : rouge / orangé / vert, câblage automatique possible. Dans la Simulation : toucher = rouge forcé ; appui long = réglages.',
        '**Gare** (point d\'arrêt) : un seul train par section ; l\'arrêt coupe toute la section. Réglages dans Mode auto › Gares.',
        '**Détecteur** : câblé comme un bouton poussoir. Capteur au choix : **ILS / contact** ou **Hall KY-035**.',
        '**Passage à niveau** : servo et feux, déclenchés par un détecteur de chaque côté (fermé par le premier, rouvert après l\'autre, avec un délai réglable).',
      ]),
      astuce('Pour un passage à niveau, pose **d\'abord** un détecteur de chaque côté, sinon le panneau le signale.'),
      par('Pour la détection des trains, un **aimant** 5×2 mm est collé à l\'avant de chaque locomotive ; '
          'environ 40 ILS sont répartis sur le circuit, au moins 2 par canton.'),
    ]),
    Chapitre('conception.niveaux', 'Niveaux, pentes, ouvrages', blocs: [
      par('Menu ⋮ › **Niveaux…** : crée des niveaux (nom + altitude en mm). L\'icône de la barre d\'outils '
          'choisit le niveau affiché ou « Tous les niveaux ».'),
      puces([
        'Chaque extrémité d\'un rail a une altitude (par défaut celle du niveau) ; la **pente** s\'en déduit.',
        'Un **pont** ou un **tunnel** se règle rail par rail (champ Ouvrage).',
        'Deux extrémités jointes à des altitudes différentes déclenchent un avertissement.',
        'Sur une **plaque tournante**, seule la voie alignée sur le pont est alimentée ; le panneau propose « Cran suivant » et le choix de la voie.',
      ]),
      par('La **vue 3D** (Simulation) montre ces altitudes : pentes adoucies, voie en hauteur sur tablier et piliers, '
          'sans remblai sous les viaducs.'),
    ]),
    Chapitre('conception.avertissements', 'Avertissements', blocs: [
      par('L\'icône triangle de la barre d\'outils résume les problèmes (nombre et gravité). La touche ouvre la liste, '
          'groupée par type :'),
      puces([
        'jonctions mal accrochées ou extrémités libres,',
        'courts-circuits et conflits de polarité,',
        'sections multi-canaux, cœur métallique,',
        'problèmes de câblage (broche non câblée, incompatibilité…).',
      ]),
      par('Toucher un avertissement **cadre le plan** sur l\'élément concerné ou ouvre l\'onglet qui le contient.'),
    ]),
    Chapitre('conception.catalogue', 'Table, catalogue, HO et HOe', blocs: [
      puces([
        '**Table du réseau** (menu ⋮) : rectangles du support (3 en C par défaut) ; cotes marquées « à vérifier » tant qu\'elles ne sont pas mesurées.',
        '**Éditeur du catalogue** : ajoute, modifie, duplique des types de rails (fichier utilisateur séparé, réinitialisable), importe / exporte le catalogue.',
        '**HO et HOe** : l\'écartement est un champ des rails et des trains. HO (16,5 mm) et HOe (9 mm) ne se raccordent jamais : sections et circuits séparés, chacun avec sa propre alimentation.',
      ]),
      astuce('Le catalogue contient du Jouef, un peu de Melchior et de Roco, dont des rails HOe (Jouef V60…V85, Roco H0e).'),
    ]),
  ]),

  // --------------------------------------------------------------------
  Chapitre('simulation', '3. Simulation', blocs: [
    par('L\'onglet **Simulation** est l\'écran du quotidien : il montre le réseau en 2D ou en 3D et le pilote, '
        'en simulation seule ou avec la carte connectée.'),
    par('Il s\'ouvre **en plein écran** : plan seul et un bouton rond « Menu ». Hors plein écran, une colonne '
        'd\'icônes à gauche donne accès au plan, à la 3D, au câblage et aux programmes par blocs.'),
  ], enfants: [
    Chapitre('simulation.ecran', 'Plein écran et menu', blocs: [
      par('Le bouton rond en haut à droite déplie le menu :'),
      puces([
        '**Pilotage des appareils** : panneau latéral (voir chapitre suivant).',
        '**Passer en 3D / en 2D**.',
        '**Mode auto**.',
        '**Lumières** : interrupteur général (actif si au moins une lampe est câblée à la carte).',
        '**Débogage carte** : fenêtre d\'échanges avec la carte.',
        '**Quitter le plein écran**.',
      ]),
      par('Hors plein écran, la colonne de gauche propose : plein écran, **plan**, **3D**, **câblage**, '
          '**programmes par blocs**, pilotage, mode auto, débogage, et **Arrêter le programme** pendant l\'exécution d\'un programme.'),
      astuce('Touche **Échap** (PC) : quitte le plein écran, puis la Simulation. Le bouton Retour de la tablette fait de même.'),
    ]),
    Chapitre('simulation.pilotage', 'Panneau de pilotage', blocs: [
      par('Le panneau **Pilotage** s\'ouvre à gauche. Le bouton rouge **TOUT ARRÊTER** reste visible '
          'au-dessus des quatre onglets :'),
      puces([
        '**Conduire** : une ligne par section alimentée avec curseur de vitesse (0 à 100 %, avec la tension en volts) et sens **Avant ▶ / ◀ Arrière**. '
            'Les plaques tournantes (choix de la voie) et les programmes (Lancer / Arrêter) y figurent aussi.',
        '**Trains** : trains posés, trains détectés non identifiés (« C\'est quel train ? »), placement, vitesses apprises.',
        '**Réseau** : aiguillages et leur position, automatismes (itinéraires, cantons, feux), boîtiers Jouef (inverseurs A / B), lampes, voies de relais.',
        '**Carte** : connexion USB ou Wi-Fi, test du matériel, croquis à téléverser.',
      ]),
      par('Une section marquée « non câblé » n\'est pas reliée à la carte : l\'écran change, rien n\'est envoyé aux rails. '
          'Une section peut aussi indiquer « Arrêtée : canton suivant occupé » (anti-collision).'),
      par('Pour une section pilotée par un **relais** (tout ou rien), le curseur est remplacé par un simple interrupteur.'),
    ]),
    Chapitre('simulation.lignes', 'Lignes et surlignage', blocs: [
      par('Quand le circuit compte plusieurs lignes (sections alimentées), la barre en bas du plan propose :'),
      puces([
        '**Surlignage : oui / non** : couleurs de sections et polarité (désactivable aussi dans Conception).',
        '**Toutes** : affiche toutes les lignes.',
        '**Une pastille par ligne** : met cette ligne en avant, les autres s\'estompent (elles restent commandables).',
      ]),
      par('Mettre une ligne en avant marche aussi en **touchant une voie** du plan ou de la 3D.'),
      par('Dans le panneau Conduire, toucher le nom d\'une section met aussi cette ligne en avant.'),
    ]),
    Chapitre('simulation.aiguillages', 'Aiguillages et plaque tournante', blocs: [
      puces([
        '**Aiguillage** : appui long sur le plan ou en 3D = position suivante. Un message le confirme.',
        '**Plaque tournante** : appui long = choix de la voie (« Voie 1 », « Voie 2 »…).',
        '**Impulsion** : le relais d\'aiguillage envoie une brève impulsion de 200 ms en 16 V alternatif sur la bobine.',
        '**Garde-fous** : un aiguillage non câblé ne peut pas être commuté ; tout refus s\'affiche dans un message.',
      ]),
      attention('Sans carte connectée, seule l\'image à l\'écran change : le message le précise (« rien n\'est envoyé au relais »).'),
    ]),
    Chapitre('simulation.decor', 'Lumières, feux, passages, détecteurs', blocs: [
      puces([
        '**Lumières** : interrupteur général ; chaque lampe a aussi son interrupteur dans Pilotage › Réseau.',
        '**Feu** : toucher = rouge forcé, re-toucher = automatique ; appui long = réglages du feu (détecteurs associés, itinéraire…).',
        '**Passage à niveau** : toucher = fermer / ouvrir à la main (« fermé » / « ouvert »).',
        '**Détecteur** : toucher simule le passage d\'un train (impulsion), utile pour tester sans matériel.',
      ]),
    ]),
    Chapitre('simulation.auto', 'Mode auto et horaires', blocs: [
      par('Menu › **Mode auto**. L\'écran comporte trois onglets (Marche, Gares, Trains).'),
      par('**Marche**'),
      puces([
        '**Démarrer / Arrêter le mode auto**, et **Tout arrêter (urgence)**.',
        'État de chaque train : roule à n %, freine pour une gare, attend avec l\'heure ou le temps restant avant le départ, repris à la main.',
        'Réglages généraux : attente en gare, attente aléatoire, vitesse par défaut, accélération, freinage.',
        '**Horloge et horaires** : active des départs à heures fixes, heure de départ de la journée et horloge accélérée (×1 à ×60).',
      ]),
      par('**Gares** : pour chaque gare, nom, détecteur d\'arrivée (sinon position estimée), « les trains s\'arrêtent ici », attente propre, '
          'freinage après détecteur ou marge avant le repère, départs à heures fixes puis cadence (toutes les n minutes).'),
      par('**Trains** : mode auto activé ou non par train, vitesse, attente.'),
      astuce('Une commande manuelle sur la section d\'un train **reprend la main** sur lui ; « Rendre à l\'auto » le rend au mode auto. '
          'Pour des arrêts indépendants, chaque train doit avoir sa propre section.'),
      attention('L\'arrêt par **position estimée** exige que le train ait été calibré (vitesses apprises entre deux ILS).'),
    ]),
    Chapitre('simulation.sons', 'Sons et annonces', blocs: [
      chemin('Conception › icône « Sons et annonces »'),
      puces([
        '**Sortie** des sons : Tablette / PC, Carte (MP3) ou Les deux.',
        '**Annonces de gare** : voix française de l\'appareil, texte personnalisable ; « Écouter l\'arrivée » pour tester, « Faire taire » pour couper.',
        '**Annonces libres** : « + Nouvelle annonce », « Écouter », « Supprimer ».',
        '**Fichiers importés** : sons à toi (non exportés avec le plan).',
      ]),
      par('Les sons se règlent dans Conception ; le mode auto, lui, les déclenche aux arrivées.'),
    ]),
    Chapitre('simulation.automatismes', 'Itinéraires, cantons, feux', blocs: [
      chemin('Simulation › Pilotage › onglet Réseau'),
      puces([
        '**Itinéraires** : « Nouvel itinéraire » (nom + position de chaque aiguillage ; « Prendre les positions actuelles » mémorise celles du plan). Les aiguillages sont commutés **un à un** pour ménager l\'alimentation 16 V.',
        '**Cantons** : règle « un seul train par canton » ; un canton occupé retient le train qui le précède (anti-collision). « Libérer » force un canton. '
            '« Détecteurs à impulsion » : le canton reste occupé jusqu\'au passage dans le suivant.',
        '**Feux** : appui long sur un feu dans la Simulation pour régler ses détecteurs et ses cantons suivants ; toucher le feu le force au rouge.',
      ]),
      attention('L\'anti-collision dépend de détecteurs **fiables** : surveille les trains tant que tu n\'es pas sûr de la détection.'),
    ]),
  ]),

  // --------------------------------------------------------------------
  Chapitre('cablage', '4. Câblage', blocs: [
    par('Le **câblage** est la vue de dessus du montage électronique : carte, modules, alimentations, rails, fils. '
        'Il s\'ouvre depuis la Simulation (hors plein écran), icône « fil ».'),
  ], enfants: [
    Chapitre('cablage.composants', 'Composants et fils', blocs: [
      puces([
        '**Ajouter un composant** : modules relais, L298N, boutons, lampes, ILS / capteurs, alimentations… ou « Composant personnalisé… » (assistant en trois étapes : modèle, broches, aperçu).',
        '**Déplacer** un composant : le glisser ; **Pivoter 90°** avec le bouton du panneau (ou la touche R).',
        '**Poser un fil** : touche une broche, puis l\'autre ; toucher dans le vide pose un coude. Couleur réglable.',
        '**Sélection** d\'un composant : nom, module actif à l\'état bas, nombre d\'inverseurs, tension (alternative ou continue), pivoter 90°, supprimer (avec ses fils), « Broches… ».',
        '**Sélection** d\'un fil : ajouter / retirer un coude, « Tracé automatique », couleur, supprimer.',
      ]),
      par('Les modules relais 5 V à optocoupleur sont actifs à l\'état bas par défaut. Les moteurs d\'aiguillage sont alimentés en 16 V alternatif, distinct du continu.'),
    ]),
    Chapitre('cablage.auto', 'Câblage automatique', blocs: [
      chemin('Câblage › bouton « Auto »'),
      etapes([
        'Touche **Auto** : l\'appli ajoute les composants manquants et câble tout.',
        'Si des fils existent déjà, choisis **Garder et compléter** ou **Tout recâbler**.',
        'Un **aperçu** précède l\'application ; **Annuler** revient en arrière en une seule fois.',
        'Le **câblage manuel** reste possible avant, après ou à la place.',
      ]),
      par('Le câblage automatique couvre les sections (canaux L298N), aiguillages (relais ou 74HC595), feux 3 couleurs, '
          'détecteurs, passages à niveau (servo) et donne au HOe ses propres L298N et alimentation.'),
    ]),
    Chapitre('cablage.assistant', 'Assistant de montage et matériel', blocs: [
      chemin('Câblage › icône « Montage et matériel »'),
      puces([
        '**Assistant de montage** : liste les fils **un par un** à cocher au fur et à mesure du montage réel.',
        '**Liste de matériel** : modules, alimentations, extensions de sorties, longueurs de fil.',
      ]),
      astuce('Les cotes des boîtiers Jouef (4 interrupteurs : un commun + 2 sorties A / B par inverseur) sont **à vérifier au multimètre**.'),
    ]),
    Chapitre('cablage.test', 'Test du matériel', blocs: [
      chemin('Simulation › Pilotage › Carte › « Test du matériel… »'),
      par('Teste les éléments câblés un à un (carte connectée requise). Pour chacun : **Tester**, puis **OK** ou **Ne marche pas**. '
          'Le titre indique le bilan (« n OK, n en panne, n à faire »), et **Copier le rapport** exporte le résultat.'),
      astuce('Très utile quand un relais d\'aiguillage ne claque pas alors que le câblage semble juste : '
          'on sépare le problème électrique du problème logiciel.'),
    ]),
    Chapitre('cablage.verification', 'Contrôles automatiques', blocs: [
      par('L\'appli vérifie en continu la compatibilité des broches, les courts-circuits directs ou par nœud, '
          'et les broches obligatoires non câblées. Les écarts apparaissent dans les **avertissements** '
          '(icône triangle) ; toucher l\'un d\'eux amène sur l\'élément.'),
    ]),
  ]),

  // --------------------------------------------------------------------
  Chapitre('blocs', '5. Programmes par blocs', blocs: [
    par('Pour automatiser sans coder : des **scripts** faits de blocs, exécutables dans la simulation ou convertis en **code Arduino**.'),
    chemin('Simulation (hors plein écran) › icône « Programmes par blocs »'),
    puces([
      '**Créer un programme**, renommer, supprimer ; choisir la **carte cible**.',
      '**Palette** : toucher un bloc l\'insère à l\'emplacement « + » ; maintenir pour le glisser dans un script.',
      '**Événements** (catégorie jaune) : un script commence par un événement de départ (sinon il est ignoré).',
      '**Exécuter / Arrêter** ; **Code Arduino** pour le voir, le copier ou l\'enregistrer.',
      '**Simulation** : une zone indique le temps, la vitesse (×), les détecteurs à toucher, l\'état des sections, aiguillages, relais, lumières, variables et un journal.',
    ]),
    astuce('Un script déclenché n\'est pas relancé tant qu\'il tourne : le code généré se comporte de la même façon.'),
    attention('Un croquis de programme par blocs **remplace** le croquis de pilotage : une fois téléversé, '
        'l\'appli ne pilote plus la carte tant que le croquis de pilotage n\'est pas remis.'),
  ]),

  // --------------------------------------------------------------------
  Chapitre('trains', '6. Trains et NFC', blocs: [
    par('L\'onglet **Trains** gère le lecteur NFC (PN532), les fiches des locomotives et leur entretien.'),
  ], enfants: [
    Chapitre('trains.lecteur', 'Lecteur NFC', blocs: [
      par('Le lecteur PN532 est relié en USB à la carte, ou en Wi-Fi via un ESP32. Un **tag** posé sur le lecteur est lu en continu.'),
      puces([
        '**USB / Wi-Fi** et **Connecter** : choix du port ou de l\'adresse de l\'ESP32.',
        '**Suspendre / Reprendre la lecture**.',
        '**Avancé** : câblage Arduino ou ESP32 du PN532 et croquis.',
        'Messages : « Approchez un tag », « Tag posé » + UID, « Lecteur PN532 en défaut », « La carte ne répond pas » (→ **Reconnecter**).',
      ]),
      astuce('Un tag lu pendant la Simulation affiche un bandeau « <train> lu » avec le bouton **Placer**.'),
    ]),
    Chapitre('trains.fiches', 'Fiches et trains', blocs: [
      puces([
        '**Ouvrir la fiche** d\'un tag : fiche de type wiki, éditable, avec sections libres.',
        '**Ajouter un train** : nom, écartement HO / HOe, couleur.',
        'Menu « Plus » d\'un train : Modifier, Retirer du plan, Supprimer le train (perd ses vitesses et son carnet).',
        '**C\'est quel train ?** : associe un train détecté non identifié à un train existant (même écartement).',
      ]),
    ]),
    Chapitre('trains.placer', 'Placer un train sur le plan', blocs: [
      etapes([
        'Lis le tag (bandeau « lu ») puis touche **Placer**, ou utilise l\'icône « placer sur un rail » dans Pilotage › Trains.',
        'Le plan s\'affiche : **touche un rail** (l\'aimant du train est au point touché).',
        'Choisis le **sens de marche** et coche « La loco roule en marche arrière » si besoin.',
      ]),
      par('Le train garde ses **vitesses apprises**. Un train HOe ne se place que sur une voie HOe (et inversement).'),
    ]),
    Chapitre('trains.vitesses', 'Vitesses apprises', blocs: [
      par('Quand un train passe sur au moins **deux ILS**, l\'appli mesure sa vitesse par tronçon et par niveau de puissance. '
          'Elle s\'en sert pour estimer sa position, arrêter en gare sans détecteur et calculer la distance parcourue.'),
      puces([
        'La fiche affiche **Vitesses apprises** (mm/s et km/h à l\'échelle) ; « Effacer les vitesses » recommence.',
        'L\'onglet Trains donne les **vitesses moyennes** par puissance.',
        'Un train détecté mais inconnu est **à recalibrer**.',
      ]),
    ]),
    Chapitre('trains.carnet', 'Carnet d\'entretien', blocs: [
      par('Pour chaque train : distance parcourue (réelle et « à l\'échelle »), distance depuis le dernier entretien, '
          'et un rappel de nettoyage tous les n mètres (« Entretien à faire »).'),
      puces([
        '**Noter un entretien** remet le compteur à zéro.',
        'La distance est **estimée** avec les vitesses apprises et les ILS, **carte connectée seulement**.',
      ]),
    ]),
  ]),

  // --------------------------------------------------------------------
  Chapitre('materiel', '7. Matériel et carte', blocs: [
    par('L\'appli pilote une carte **Arduino Uno / Mega** (USB) ou **ESP32** (Wi-Fi), alimentée en 10 à 16 V, '
        'qui commande L298N, relais, lumières et lit les détecteurs.'),
  ], enfants: [
    Chapitre('materiel.cartes', 'Cartes et connexion', blocs: [
      puces([
        'Menu ⋮ › **Interfaces Arduino…** : déclare les cartes et leur liaison (USB ou Wi-Fi + adresse).',
        'Simulation › Pilotage › **Carte** : choisis USB (port, bouton d\'actualisation) ou Wi-Fi ESP32 (adresse), puis **Connecter / Déconnecter**.',
        'Option : cartes **Uno / Mega** avec leurs E/S relayées par un **ESP32 en Wi-Fi** (pont).',
        '**Sécurités** : impulsions d\'aiguillage limitées à 200 ms ; la traction s\'arrête si la carte reste 3 secondes sans nouvelle de l\'appli.',
      ]),
      attention('Une carte USB qui redémarre toutes les quelques secondes est le signe d\'un port rouvert en boucle : '
          'l\'appli laisse désormais le port ouvert pour ne pas la remettre à zéro.'),
    ]),
    Chapitre('materiel.croquis', 'Croquis à téléverser', blocs: [
      chemin('Simulation › Pilotage › Carte › « Croquis à téléverser sur la carte… »'),
      par('Fenêtre à quatre onglets : **Réglages**, **Câblage**, **Code**, **Aide**.'),
      puces([
        '**Mode simple** (par défaut) : carte cible, lecteur NFC PN532, pont Wi-Fi ESP32.',
        '**Réglages avancés** : Wi-Fi (point d\'accès ou ma box, SSID, mot de passe, port, IP fixe), sécurité et temps (impulsion, repos, chien de garde, débit), fonctions incluses (boutons, lumières, feux, passages, détecteurs, MP3, messages DBG), broches et temps du PN532.',
        '**PN532 sur l\'ESP32 du pont** : l\'ESP32 envoie lui-même les tags en Wi-Fi, l\'Arduino garde les rails.',
        'Chaque réglage a une icône **ⓘ** (« Que fait ce réglage ? »). « Rétablir les réglages par défaut » annule tout.',
        'Copier, partager ou enregistrer le code ; le câblage propre aux réglages est listé.',
      ]),
      par('Mode « box » : la carte rejoint ton Wi-Fi ; sans réponse en 15 s, elle ouvre un point d\'accès de secours « Reseaux ».'),
      attention('Après un changement de réglages ou de version, **téléverse à nouveau** le croquis dans la carte.'),
    ]),
    Chapitre('materiel.debug', 'Fenêtre de débogage', blocs: [
      chemin('Menu ⋮ › « Fenêtre de débogage », ou Simulation › « Débogage carte »'),
      par('Fenêtre flottante, déplaçable par son en-tête, redimensionnable par le coin, réductible en pastille. Elle affiche tout ce que l\'appli '
          'envoie à la carte et ce qu\'elle en reçoit.'),
      puces([
        'En-tête : état de la liaison (**PRÊTE**, **CONNEXION**, **MUETTE**, **COUPÉE**) et message.',
        'Filtres : **Envoyé (TX)**, **Reçu (RX)**, **Liaison**, **Sans PING / OK**.',
        '**Copier le journal**, **Effacer**, **Réduire**, **Fermer**.',
        'Champ de saisie + **Envoyer** : envoie une commande brute à la carte.',
      ]),
      astuce('Pour un bug, copie le journal et envoie-le : il montre exactement ce qui a été échangé.'),
    ]),
    Chapitre('materiel.depannage', 'Dépannage', blocs: [
      puces([
        '**Rien ne bouge** : carte connectée ? voyant vert ? réseau alimenté ? section « non câblée » ?',
        '**Un relais d\'aiguillage ne claque pas** : Test du matériel, puis vérifier l\'alimentation 16 V alternatif et le sens « actif à l\'état bas ».',
        '**NFC muet** : reconnecter, retéléverser le croquis, vérifier les fils du PN532 (soudés de préférence) et l\'alimentation.',
        '**Trop de PING / carte saturée** : filtre « Sans PING / OK » dans le débogage ; réduire les fonctions incluses dans le croquis.',
        '**Un train s\'arrête sans raison** : canton suivant occupé, détecteur qui colle, ou mode auto actif.',
      ]),
      attention('Les fonctions matérielles récentes ont été vérifiées en génération de code et en compilation, '
          'pas toutes sur le circuit réel : signale tout comportement inattendu.'),
    ]),
  ]),

  // --------------------------------------------------------------------
  Chapitre('astuces', '8. Gestes et raccourcis', blocs: [
    puces([
      '**Plan** : glisser = déplacer, pincer / molette = zoomer.',
      '**Appui long** : multi-sélection (Conception), commutation d\'un aiguillage ou d\'une plaque (Simulation).',
      '**Toucher** : sélectionner, poser, ou commander (feu, passage, détecteur).',
      '**Clavier (PC)** : Ctrl+Z annuler, Ctrl+Y rétablir, Ctrl+D dupliquer, Suppr supprimer, R / Maj+R tourner, Alt suspend l\'aimantation, Échap quitte.',
      '**Info-bulles** : maintenir ou survoler une icône affiche son nom.',
      '**Fenêtres flottantes** (débogage, guide) : glisser l\'en-tête pour déplacer, le coin pour redimensionner, « Réduire » pour une pastille.',
    ]),
    astuce('Ce guide reste affiché au-dessus de tous les écrans : tu peux le lire tout en essayant la fonction décrite.'),
  ]),
]);
