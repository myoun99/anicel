## Nouveautés de cette version

## Nouveau

- **Des poignées plus faciles à saisir** — Les coins et points de grille de la boîte de transformation, les poignées d'un tracé, les poignées des clés du graphe de piste, les points de la courbe de pression et les poignées d'un guide sont petits au repos et prennent la taille de la zone qui les saisit (16 px) tant que le pointeur les survole ou les tient.
- **Le nom des séries numérotées dans la fenêtre d'importation** — Une ligne qui regroupe une série numérotée affiche son étendue dans son nom, par exemple « B1–B5 », au lieu de la cellule d'options.

## Améliorations

- **À l'ouverture de la boîte de transformation** — Les tuiles que la sélection couvre entièrement sont soulevées telles quelles, sans travail sur les pixels : l'ouvrir sur plusieurs images n'attend plus le GPU.
- **Pendant une rotation ou un redimensionnement** — L'aperçu de la transformation n'attend plus le GPU.
- **La fenêtre d'attente au lancement** — La fenêtre d'attente reste jusqu'à ce que le moteur de dessin ait tout compilé. Le moment de lenteur qui suivait sa fermeture disparaît ; en contrepartie, un premier lancement qui doit compiler garde la fenêtre d'attente un peu plus longtemps.
- **Le canevas entre 50 et 100 %** — À ces zooms, le canevas est échantillonné en bilinéaire, ce qui allège le dessin de l'écran.
- **Plugins d'effets** — L'exécution d'un plugin ne retient plus le moteur de dessin : les autres dessins ne l'attendent plus. Relancé sur la même image, il ne redessine que ce que les endroits modifiés atteignent, et les étapes que le plugin recouvre ne sont pas produites.
- **La mémoire des cellulos** — Une tuile qui a un enregistrement de trait ne garde pas de copie en RAM à part : les cellulos dessinés utilisent moins de mémoire.
- **Supprimer une couleur sur plusieurs blocs** — Le travail fait à l'avance sur les cellulos n'arrête plus l'écran en attendant le GPU.
- **Quand la lecture manque de mémoire** — Si un plan ne tient pas dans la place de lecture, les images hors du passage qui tient à partir de la tête de lecture (comme la partie déjà jouée) sont libérées à l'avance pour faire place à celles qui arrivent.
- **En déplaçant le pointeur** — Moins de choses sont redessinées quand le pointeur passe sur les barres de défilement, le dock, les échantillons de couleur, la palette, les boutons de clé d'une piste de la timeline et les cases de la liste des brosses.

## Corrections

- Le son exporté omettait les filtres d'un calque, comme son égaliseur.
- La fenêtre d'importation demandait s'il fallait adapter la fréquence d'images d'une vidéo même décochée, qui n'était donc pas importée.
- Sur Android, l'application redémarrait quand un clavier sortait de veille, ou quand le réglage d'écran HDR, de DeX ou de texte en gras changeait.
