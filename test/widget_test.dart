    // Les voies sont triées (0, 3, 12) : l'état de la voie 3 est son rang.
    p.etat = plaque.plaque!.sorties.indexOf(3);
    expect(p.etat, 1);
