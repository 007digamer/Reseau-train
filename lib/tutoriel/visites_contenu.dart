// V5.7 : contenu des visites guidées — la visite « Prise en main » (bouton de
// l'écran d'accueil) et une visite par chapitre du guide (« Me montrer à l'écran »).
import 'ancres.dart';
import 'visite.dart';

bool _absent(String ancre) => !ancreAffichee(ancre);

/// Étape d'information sur un élément ; sautée s'il n'existe pas (réseau vide…).
EtapeVisite _info(
  String titre,
  String texte,
  String ancre, {
  Ctx ctx = Ctx.aucun,
  int? pilotage,
  bool menu = false,
  List<String> puces = const [],
  String? astuce,
  bool passe = false,
  bool Function()? ignorer,
}) =>
    EtapeVisite(
      titre: titre,
      texte: texte,
      ancre: ancre,
      ctx: ctx,
      pilotage: pilotage,
      menu: menu,
      puces: puces,
      astuce: astuce,
      passe: passe,
      ignorer: ignorer,
    );

/// Étape « touche ici » : passe seule à la suite dès que [fait] est vrai.
EtapeVisite _geste(
  String titre,
  String texte,
  String ancre,
  String consigne,
  bool Function() fait, {
  Ctx ctx = Ctx.aucun,
  int? pilotage,
  bool menu = false,
  bool Function()? ignorer,
}) =>
    EtapeVisite(
      titre: titre,
      texte: texte,
      ancre: ancre,
      ctx: ctx,
      pilotage: pilotage,
      menu: menu,
      consigne: consigne,
      fait: fait,
      ignorer: ignorer,
    );

EtapeVisite _carte(String titre, String texte, {List<String> puces = const [], String? astuce}) =>
    EtapeVisite(titre: titre, texte: texte, puces: puces, astuce: astuce);

bool _menuOuvert() => rectAncre('menu-simulation') != null;
bool _panneauOuvert() => rectAncre('pilotage-panneau') != null;

/// Étapes pour ouvrir le câblage (vue en fenêtre) et attendre qu'il s'affiche.
List<EtapeVisite> _ouvrirCablage() => [
      _geste(
        'Ouvrir le câblage',
        'Le **câblage** se trouve dans la colonne d\'icônes de la Simulation.',
        'sim-col-cablage',
        'Touche l\'icône « Câblage »',
        () => rectAncre('cablage-ajouter') != null || rectAncre('cablage-montage') != null,
        ctx: Ctx.simulationFenetre,
      ),
    ];

// ===================================================================== base

/// « Tutoriel : prise en main » — piloter le réseau, pour quelqu'un qui découvre.
Visite visiteBase() => Visite([
      _carte(
        'Bienvenue !',
        'Je vais te montrer **sur l\'écran même** comment piloter le réseau de trains. '
            'Chaque fois, un cadre lumineux entoure ce qu\'il faut toucher.',
        puces: [
          'Quand une étape dit « Touche… », fais-le vraiment : la suite s\'affiche toute seule.',
          '« Suivant » ou « Passer » avancent sans rien faire.',
          'La croix en haut de la bulle quitte la visite à tout moment.',
        ],
      ),
      _geste(
        'Crée ton premier réseau',
        'Aucun réseau n\'existe encore (un réseau = un circuit). Crée-en un : donne-lui un nom, '
            'valide la table, et la visite continue toute seule.',
        'accueil-nouveau',
        'Touche « Nouveau réseau »',
        () => tutoOnglet.value != null,
        ctx: Ctx.accueil,
        ignorer: () => tutoOnglet.value != null || rectAncre('accueil-reseau-0') != null,
      ),
      _geste(
        'Ouvre ton réseau',
        'Chaque ligne de la liste est un réseau.',
        'accueil-reseau-0',
        'Touche le nom du réseau',
        () => tutoOnglet.value != null,
        ctx: Ctx.accueil,
        ignorer: () => rectAncre('accueil-reseau-0') == null,
      ),
      _geste(
        'Va sur « Simulation »',
        'Un réseau a trois onglets : **Conception** (dessiner), **Simulation** (conduire) et **Trains**. '
            'Pour conduire, c\'est la Simulation.',
        'onglet-1',
        'Touche « Simulation »',
        () => tutoOnglet.value == 1,
        ctx: Ctx.projet,
      ),
      _info(
        'Le plan du réseau',
        'Voici ton circuit, en plein écran. Les rails alimentés sont colorés ; les trains apparaissent dessus.',
        'sim-plan',
        ctx: Ctx.simulation,
        passe: true,
        astuce: 'Pince deux doigts pour zoomer, glisse pour déplacer le plan.',
      ),
      _geste(
        'Le bouton « Menu »',
        'Tout se commande depuis ce bouton rond.',
        'flottant-menu',
        'Touche le bouton Menu',
        _menuOuvert,
        ctx: Ctx.simulation,
      ),
      _info(
        'Le menu',
        'Voici ce que tu y trouves :',
        'menu-simulation',
        ctx: Ctx.simulation,
        menu: true,
        puces: [
          '**Pilotage des appareils** : les manettes des trains.',
          '**Passer en 3D** : voir le réseau en relief.',
          '**Mode auto** : les trains roulent seuls.',
          '**Lumières**, **Débogage**, **Quitter le plein écran**.',
        ],
      ),
      _geste(
        'Ouvre le pilotage',
        'C\'est ici que tu conduis.',
        'menu-pilotage',
        'Touche « Pilotage des appareils »',
        _panneauOuvert,
        ctx: Ctx.simulation,
        menu: true,
      ),
      _info(
        'Le panneau de pilotage',
        'Il s\'ouvre à gauche, avec **quatre onglets** : Conduire, Trains, Réseau et Carte.',
        'pilotage-panneau',
        ctx: Ctx.simulation,
        pilotage: 0,
      ),
      _info(
        'TOUT ARRÊTER',
        'En cas de souci, ce gros bouton rouge **coupe le courant partout**, immédiatement. Il reste toujours visible.',
        'pilotage-tout-arreter',
        ctx: Ctx.simulation,
        pilotage: 0,
      ),
      _info(
        'Faire rouler un train',
        'Dans **Conduire**, chaque section de voie a un **curseur de vitesse** et un sens **Avant / Arrière**. '
            'Glisse le curseur vers la droite pour accélérer, ramène-le à 0 pour arrêter.',
        'pilotage-premiere-section',
        ctx: Ctx.simulation,
        pilotage: 0,
        passe: true,
        ignorer: () => _panneauOuvert() && tutoPilotage.value == 0 && _absent('pilotage-premiere-section'),
      ),
      _info(
        'Les quatre onglets',
        'Touche-les pour voir : **Trains** (placer et reconnaître les locomotives), '
            '**Réseau** (aiguillages, lumières, automatismes) et **Carte** (connexion au matériel).',
        'onglets-pilotage',
        ctx: Ctx.simulation,
        pilotage: 0,
        passe: true,
      ),
      _info(
        'La carte électronique',
        'Dans **Carte**, tu connectes la tablette à la carte qui envoie le courant aux rails. '
            'Sans connexion, tu peux tout essayer en **simulation** : rien n\'est envoyé aux vrais rails.',
        'pilotage-connexion',
        ctx: Ctx.simulation,
        pilotage: 3,
      ),
      _info(
        'Les aiguillages',
        '**Maintiens ton doigt** sur un aiguillage du plan pour le faire changer de direction. '
            'Essaie sur celui qui est éclairé.',
        'plan-aiguillage',
        ctx: Ctx.simulation,
        pilotage: -1,
        passe: true,
        ignorer: () => rectAncre('plan-aiguillage') == null,
      ),
      _info(
        'Les lignes',
        'Cette zone liste les **lignes** du réseau : touche l\'une d\'elles pour la mettre en évidence sur le plan.',
        'sim-lignes',
        ctx: Ctx.simulation,
        pilotage: -1,
        passe: true,
        ignorer: () => rectAncre('sim-lignes') == null,
      ),
      _info(
        'Mode auto',
        'Dans le menu, **Mode auto** fait circuler les trains tout seuls, selon les horaires prévus.',
        'menu-auto',
        ctx: Ctx.simulation,
        menu: true,
      ),
      _info(
        'Quitter',
        '**Quitter le plein écran** fait revenir la barre des onglets ; la flèche ← en haut à gauche ramène à la liste des réseaux.',
        'menu-quitter',
        ctx: Ctx.simulation,
        menu: true,
      ),
      _carte(
        'C\'est tout !',
        'Tu sais ouvrir un réseau, ouvrir le pilotage, faire rouler un train, changer un aiguillage et tout arrêter.',
        astuce: 'Pour aller plus loin : bouton « Guide complet » de l\'écran d\'accueil.',
      ),
    ]);

// ================================================================ chapitres

Visite _accueil() => Visite([
      _info('Thème', 'Bascule entre clair et sombre.', 'accueil-theme', ctx: Ctx.accueil),
      _info('Nouveau réseau', 'Crée un réseau vide, ou à partir d\'un modèle.', 'accueil-nouveau', ctx: Ctx.accueil),
      _info('Importer', 'Ouvre un réseau enregistré dans un fichier (sauvegarde, partage).', 'accueil-importer',
          ctx: Ctx.accueil),
      _info('Catalogue', 'Gère les pièces disponibles : rails, aiguillages, décors.', 'accueil-catalogue',
          ctx: Ctx.accueil),
      _info('Prise en main', 'Lance la visite de base : piloter le réseau pas à pas.', 'accueil-tuto-base',
          ctx: Ctx.accueil),
      _info('Guide complet', 'Ouvre le guide à arborescence que tu lis en ce moment.', 'accueil-tuto-guide',
          ctx: Ctx.accueil),
      _info('Un réseau', 'Touche une ligne pour ouvrir le réseau.', 'accueil-reseau-0',
          ctx: Ctx.accueil, ignorer: () => rectAncre('accueil-reseau-0') == null),
    ]);

Visite _onglets() => Visite([
      _info('Conception', 'Dessiner le réseau : poser, assembler et régler les rails.', 'onglet-0', ctx: Ctx.projet),
      _info('Simulation', 'Conduire le réseau, en 2D ou en 3D.', 'onglet-1', ctx: Ctx.projet),
      _info('Trains', 'Fiches des trains, lecteur NFC, carnet d\'entretien.', 'onglet-2', ctx: Ctx.projet),
      _info('Retour', 'Revient à la liste des réseaux (enregistrement automatique).', 'barre-retour',
          ctx: Ctx.projet),
      _info('Annuler', 'Annule la dernière modification faite à la conception.', 'barre-annuler', ctx: Ctx.projet,
          ignorer: () => rectAncre('barre-annuler') == null),
      _info('Menu ⋮', 'Enregistrer, exporter, prise en main…', 'barre-menu', ctx: Ctx.projet,
          ignorer: () => rectAncre('barre-menu') == null),
    ]);

EtapeVisite _outil(String id, String titre, String texte) =>
    _info(titre, texte, 'outil-$id', ctx: Ctx.conception, ignorer: () => _absent('outil-$id'));

Visite _outilsConception() => Visite([
      _info('Le plan', 'Ton réseau se dessine ici. Glisse pour déplacer, pince pour zoomer.', 'conception-plan',
          ctx: Ctx.conception),
      _outil('selection', 'Sélection', 'L\'outil par défaut : touche un rail pour le sélectionner, glisse-le pour le déplacer.'),
      _outil('deplacer', 'Déplacer la vue', 'Glisser = déplacer le plan.'),
      _outil('ciseaux', 'Coupure', 'Sépare électriquement deux rails voisins.'),
      _outil('eclair', 'Alimentation', 'Pose un point d\'alimentation du courant.'),
      _outil('feu', 'Feu', 'Pose un feu tricolore.'),
      _outil('gare', 'Gare', 'Pose une gare.'),
      _outil('detecteur', 'Détecteur', 'Détecte le passage d\'un train.'),
      _outil('passage', 'Passage à niveau', 'Pose un passage à niveau.'),
      _outil('regle', 'Mètre ruban', 'Glisse d\'un point à l\'autre pour lire la distance réelle.'),
      _outil('surlignage', 'Surlignage', 'Affiche ou masque les couleurs des sections.'),
      _outil('polarite', 'Polarité', 'Affiche les flèches + / − du courant.'),
      _outil('son', 'Sons', 'Réglages des sons et annonces.'),
      _outil('aimant', 'Aimantation', 'Les rails s\'accrochent entre eux.'),
      _outil('tournerG', 'Rotation −15°', 'Fait pivoter la sélection vers la gauche.'),
      _outil('tournerD', 'Rotation +15°', 'Fait pivoter la sélection vers la droite.'),
      _outil('dupliquer', 'Dupliquer', 'Copie la sélection.'),
      _outil('poubelle', 'Supprimer', 'Supprime la sélection.'),
      _outil('ajuster', 'Ajuster la vue', 'Cadre tout le réseau à l\'écran.'),
      _outil('cible', 'Aller à…', 'Centre la vue sur un rail.'),
      _outil('calques', 'Niveaux', 'Choisis le niveau affiché ou gère les niveaux.'),
      _outil('nuancier', 'Sections', 'Liste et couleurs des sections.'),
      _outil('attention', 'Avertissements', 'Liste des problèmes détectés sur le réseau.'),
      _outil('livre', 'Catalogue', 'Affiche ou masque le catalogue de pièces à droite.'),
      _info('Barre d\'état', 'Nombre de rails, de sections, longueur totale, et le geste possible avec l\'outil actif.',
          'conception-etat', ctx: Ctx.conception, ignorer: () => _absent('conception-etat')),
    ]);

Visite _rails() => Visite([
      _info('Choisir une pièce', 'Touche une pièce du **catalogue**, puis pose-la sur le plan. '
          'Rapproche-la d\'un autre rail : elle s\'accroche toute seule.', 'conception-catalogue',
          ctx: Ctx.conception, ignorer: () => _absent('conception-catalogue')),
      _info('Le plan', 'Glisse un rail pour le déplacer ; les extrémités compatibles s\'aimantent.', 'conception-plan',
          ctx: Ctx.conception),
      _outil('aimant', 'Aimantation', 'Désactive l\'accrochage si tu veux placer une pièce sans qu\'elle s\'aimante.'),
    ]);

Visite _proprietes() => Visite([
      _info('Sélectionne un rail', 'Touche un rail pour sélectionner ses propriétés.', 'conception-plan',
          ctx: Ctx.conception, passe: true),
      _info('Propriétés', 'Ici : position, angle, niveau, section et réglages du rail sélectionné.',
          'conception-proprietes', ctx: Ctx.conception, ignorer: () => _absent('conception-proprietes')),
    ]);

Visite _sections() => Visite([
      _outil('ciseaux', 'Coupure', 'Pose une coupure pour séparer deux zones de voie.'),
      _outil('eclair', 'Alimentation', 'Chaque section a besoin d\'une alimentation.'),
      _outil('nuancier', 'Sections', 'Liste des sections, avec leur couleur.'),
      _outil('surlignage', 'Surlignage', 'Montre les sections en couleur sur le plan.'),
      _outil('polarite', 'Polarité', 'Montre le sens du courant (+ / −).'),
    ]);

Visite _objets() => Visite([
      _outil('feu', 'Feu', 'Un feu tricolore, relié aux automatismes.'),
      _outil('gare', 'Gare', 'Une gare, avec arrêts et horaires.'),
      _outil('detecteur', 'Détecteur', 'Signale qu\'un train passe : base des cantons.'),
      _outil('passage', 'Passage à niveau', 'Barrières et feux, déclenchés par les détecteurs.'),
    ]);

Visite _niveaux() => Visite([
      _outil('calques', 'Niveaux', 'Choisis le niveau à afficher, ajoute-en ou règle les pentes et ouvrages.'),
    ]);

Visite _avertissements() => Visite([
      _outil('attention', 'Avertissements', 'Touche ce bouton : la liste des problèmes (rails non reliés, section sans alimentation…) s\'affiche.'),
      _info('Barre d\'état', 'Le résumé du réseau, en bas.', 'conception-etat', ctx: Ctx.conception,
          ignorer: () => _absent('conception-etat')),
    ]);

Visite _catalogue() => Visite([
      _outil('livre', 'Afficher le catalogue', 'Ce bouton ouvre ou ferme le catalogue.'),
      _info('Le catalogue', 'Rails droits, courbes, aiguillages… Choisis aussi ici l\'échelle (HO, HOe).',
          'conception-catalogue', ctx: Ctx.conception, ignorer: () => _absent('conception-catalogue')),
    ]);

List<EtapeVisite> _menuSimulation() => [
      _geste('Ouvre le menu', 'Le menu de la Simulation.', 'flottant-menu', 'Touche le bouton Menu', _menuOuvert,
          ctx: Ctx.simulation),
      _info('Pilotage', 'Ouvre le panneau de commande.', 'menu-pilotage', ctx: Ctx.simulation, menu: true),
      _info('2D / 3D', 'Bascule entre plan et vue en relief.', 'menu-vue', ctx: Ctx.simulation, menu: true),
      _info('Mode auto', 'Les trains circulent seuls.', 'menu-auto', ctx: Ctx.simulation, menu: true),
      _info('Lumières', 'Interrupteur général des lampes câblées.', 'menu-lumieres', ctx: Ctx.simulation, menu: true,
          ignorer: () => _menuOuvert() && _absent('menu-lumieres')),
      _info('Débogage', 'Fenêtre d\'échanges avec la carte.', 'menu-debug', ctx: Ctx.simulation, menu: true),
      _info('Quitter', 'Quitte le plein écran.', 'menu-quitter', ctx: Ctx.simulation, menu: true),
    ];

List<EtapeVisite> _panneau() => [
      ..._ouvrirPanneau(),
      _info('TOUT ARRÊTER', 'Coupe le courant partout.', 'pilotage-tout-arreter', ctx: Ctx.simulation, pilotage: 0),
      _info('Conduire', 'Une ligne par section : curseur de vitesse et sens.', 'onglets-pilotage#0/4',
          ctx: Ctx.simulation, pilotage: 0),
      _info('Trains', 'Trains posés, trains détectés, placement, vitesses apprises.', 'onglets-pilotage#1/4',
          ctx: Ctx.simulation, pilotage: 1),
      _info('Réseau', 'Aiguillages, automatismes, boîtiers Jouef, lampes.', 'onglets-pilotage#2/4',
          ctx: Ctx.simulation, pilotage: 2),
      _info('Carte', 'Connexion, test du matériel, croquis à téléverser.', 'onglets-pilotage#3/4',
          ctx: Ctx.simulation, pilotage: 3),
    ];

List<EtapeVisite> _ouvrirPanneau() => [
      _geste('Ouvre le pilotage', 'Le panneau de commande se trouve dans le menu.', 'flottant-menu',
          'Touche le bouton Menu', () => _menuOuvert() || _panneauOuvert(), ctx: Ctx.simulation,
          ignorer: _panneauOuvert),
      _geste('Pilotage', 'Touche cette entrée.', 'menu-pilotage', 'Touche « Pilotage des appareils »', _panneauOuvert,
          ctx: Ctx.simulation, menu: true, ignorer: _panneauOuvert),
    ];

Visite _lignes() => Visite([
      _info('Lignes', 'Touche une ligne pour la mettre en évidence sur le plan.', 'sim-lignes',
          ctx: Ctx.simulation, pilotage: -1, passe: true,
          ignorer: () => rectAncre('sim-lignes') == null),
    ]);

Visite _aiguillages() => Visite([
      _info('Aiguillage', '**Appui long** sur un aiguillage pour le changer de direction. '
          'Il y a aussi la liste dans le panneau, onglet **Réseau**.', 'plan-aiguillage', ctx: Ctx.simulation,
          pilotage: -1, passe: true, ignorer: () => rectAncre('plan-aiguillage') == null),
      _info('Onglet Réseau', 'La liste de tous les aiguillages et leur position.', 'onglets-pilotage#2/4',
          ctx: Ctx.simulation, pilotage: 2),
    ]);

Visite _auto() => Visite([
      _info('Mode auto', 'Lance les trains seuls selon les horaires.', 'menu-auto', ctx: Ctx.simulation, menu: true),
    ]);

Visite _decor() => Visite([
      _info('Lumières', 'L\'interrupteur général est dans le menu (si des lampes sont câblées).', 'menu-lumieres',
          ctx: Ctx.simulation, menu: true, ignorer: () => _menuOuvert() && _absent('menu-lumieres')),
      _info('Réseau', 'Feux, passages à niveau et détecteurs se règlent dans l\'onglet Réseau du pilotage.',
          'onglets-pilotage#2/4', ctx: Ctx.simulation, pilotage: 2),
    ]);

Visite _cablage() => Visite([
      ..._ouvrirCablage(),
      _info('Ajouter', 'Ajoute un composant (carte, relais, lampe…).', 'cablage-ajouter',
          ctx: Ctx.simulationFenetre, ignorer: () => _absent('cablage-ajouter')),
      _info('Câblage automatique', 'Propose les fils à ta place.', 'cablage-auto', ctx: Ctx.simulationFenetre,
          ignorer: () => _absent('cablage-auto')),
      _info('Montage', 'Assistant pas à pas pour câbler le vrai matériel.', 'cablage-montage',
          ctx: Ctx.simulationFenetre, ignorer: () => _absent('cablage-montage')),
    ]);

Visite _blocs() => Visite([
      _info('Programmes par blocs', 'Des programmes (itinéraires, séquences) s\'assemblent comme des briques. '
          'Ouvre cette icône pour les créer.', 'sim-col-blocs', ctx: Ctx.simulationFenetre),
    ]);

Visite _trains() => Visite([
      _info('Réglages', 'Réglages du lecteur NFC et des trains.', 'trains-reglages', ctx: Ctx.trains,
          ignorer: () => _absent('trains-reglages')),
      _info('Lecteur NFC', 'Approche un train étiqueté du lecteur : sa fiche s\'ouvre.', 'trains-lecteur',
          ctx: Ctx.trains, ignorer: () => _absent('trains-lecteur')),
    ]);

Visite _lecteur() => Visite([
      _info('Lecteur NFC', 'Approche un train étiqueté du lecteur : sa fiche s\'ouvre.', 'trains-lecteur',
          ctx: Ctx.trains, ignorer: () => _absent('trains-lecteur')),
    ]);

Visite _carteMateriel(String ancre, String titre, String texte) => Visite([
      ..._ouvrirPanneau(),
      _info(titre, texte, ancre, ctx: Ctx.simulation, pilotage: 3),
    ]);

Visite _debug() => Visite([
      _info('Débogage', 'Ouvre la fenêtre d\'échanges avec la carte.', 'menu-debug|sim-col-debug',
          ctx: Ctx.simulationQuelconque, menu: true),
    ]);

/// Visites proposées par « Me montrer à l'écran », par identifiant de chapitre.
final Map<String, Visite Function()> kVisitesChapitre = {
  'demarrer': visiteBase,
  'demarrer.accueil': _accueil,
  'demarrer.onglets': _onglets,
  'conception.outils': _outilsConception,
  'conception.rails': _rails,
  'conception.proprietes': _proprietes,
  'conception.sections': _sections,
  'conception.objets': _objets,
  'conception.niveaux': _niveaux,
  'conception.avertissements': _avertissements,
  'conception.catalogue': _catalogue,
  'simulation.ecran': () => Visite(_menuSimulation()),
  'simulation.pilotage': () => Visite(_panneau()),
  'simulation.lignes': _lignes,
  'simulation.aiguillages': _aiguillages,
  'simulation.decor': _decor,
  'simulation.auto': _auto,
  'cablage': _cablage,
  'cablage.composants': _cablage,
  'cablage.auto': _cablage,
  'cablage.assistant': _cablage,
  'cablage.test': () => _carteMateriel('pilotage-test', 'Test du matériel', 'Teste les sorties de la carte une par une.'),
  'blocs': _blocs,
  'trains': _trains,
  'trains.lecteur': _lecteur,
  'materiel.cartes': () => _carteMateriel('pilotage-connexion', 'Connexion', 'Choisis USB ou Wi-Fi et connecte la carte.'),
  'materiel.croquis': () => _carteMateriel('pilotage-croquis', 'Croquis', 'Téléverse le programme sur la carte.'),
  'materiel.debug': _debug,
};
