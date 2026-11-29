## Nouveautés de cette version

## Nouveau

- **Des poignées plus faciles à saisir** — Les coins et points de grille de la boîte de transformation, les poignées d'un tracé, les poignées des clés du graphe de piste, les points de la courbe de pression et les poignées d'un guide sont petits au repos et prennent la taille de la zone qui les saisit (16 px) tant que le pointeur les survole ou les tient.
- **Le nom des séries numérotées dans la fenêtre d'importation** — Une ligne qui regroupe une série numérotée affiche son étendue dans son nom, par exemple « B1–B5 », au lieu de la cellule d'options.
- **Quand l'application s'arrête pendant un enregistrement** — Si l'application s'arrête pendant « Enregistrer sous », le lancement suivant demande s'il faut ouvrir le fichier laissé dans un nouvel onglet. Cet onglet n'a pas encore d'emplacement : son prochain enregistrement commence par la fenêtre d'enregistrement.
- **Une cellule d'étiquette de couleur dans la fenêtre d'importation** — Chaque ligne qui deviendra un calque reçoit son étiquette de couleur avant d'entrer. Elle part de l'étape indiquée par le nom du dossier et des lettres de correction du nom de l'image (a1s → directeur d'animation, etc.), en majuscules comme en minuscules. Une correction dont l'étape est inconnue entre en LO directeur d'animation, une image qui n'est pas un cellulo comme _BG en LO matériel, et une image qu'aucune règle ne désigne entre sans étiquette.
- **Choisir les lignes de la fenêtre d'importation** — Les lignes se choisissent comme celles du rail des calques. Faites glisser pour en choisir plusieurs, changez une cellule sur toutes les lignes choisies à la fois, et faites glisser sur une cellule marche/arrêt pour basculer plusieurs lignes comme la visibilité des calques. L'aperçu montre la ligne sur laquelle on se tient, et « Tout sélectionner » se trouve à la place vide de l'en-tête.
- **Ouvrir des fichiers sur iPad et Mac** — Toucher un fichier .anicel dans l'app Fichiers de l'iPad ou dans le Finder du Mac ouvre ce fichier.

## Améliorations

- **À l'ouverture de la boîte de transformation** — Les tuiles que la sélection couvre entièrement sont soulevées telles quelles, sans travail sur les pixels : l'ouvrir sur plusieurs images n'attend plus le GPU. Le premier étirement après l'ouverture n'attend plus non plus le soulèvement.
- **Pendant une rotation ou un redimensionnement** — L'aperçu de la transformation n'attend plus le GPU.
- **La fenêtre d'attente au lancement** — La fenêtre d'attente reste jusqu'à ce que le moteur de dessin ait tout compilé. Le moment de lenteur qui suivait sa fermeture disparaît ; en contrepartie, un premier lancement qui doit compiler garde la fenêtre d'attente un peu plus longtemps.
- **Le canevas entre 50 et 100 %** — À ces zooms, le canevas est échantillonné en bilinéaire, ce qui allège le dessin de l'écran.
- **Plugins d'effets** — L'exécution d'un plugin ne retient plus le moteur de dessin : les autres dessins ne l'attendent plus. Relancé sur la même image, il ne redessine que ce que les endroits modifiés atteignent, et les étapes que le plugin recouvre ne sont pas produites.
- **La mémoire des cellulos** — Une tuile qui a un enregistrement de trait ne garde pas de copie en RAM à part : les cellulos dessinés utilisent moins de mémoire. Les collages, déplacements, transformations validées, remplissages, sélections effacées, flous, retouches de couleur (Remplacer la couleur, Effacer les pixels, Binariser, Supprimer la couleur, Conserver la couleur), résultats des plugins d'effets, ainsi que les images issues de texte, d'étiquettes de numéro de cellulo et de calques vectoriels .clip font désormais de même : ils ne sont plus copiés en RAM quand vous faites une pause. Les images restent identiques.
- **Supprimer une couleur sur plusieurs blocs** — Le travail fait à l'avance sur les cellulos n'arrête plus l'écran en attendant le GPU.
- **Quand la lecture manque de mémoire** — Si un plan ne tient pas dans la place de lecture, les images hors du passage qui tient à partir de la tête de lecture (comme la partie déjà jouée) sont libérées à l'avance pour faire place à celles qui arrivent.
- **En déplaçant le pointeur** — Moins de choses sont redessinées quand le pointeur passe sur les barres de défilement, le dock, les échantillons de couleur, la palette, les boutons de clé d'une piste de la timeline et les cases de la liste des brosses.
- **Rastériser une référence immobile** — Rastériser une ligne déplacée par un effet de référence (comme le papier) cuit l'image là où elle se trouve, sans clé de transformation, quand elle ne bouge pas. Une ligne qui bouge garde ses clés de transformation comme avant.
- **Préchauffage de la lecture** — En composant une image, la dernière passe écrit le résultat directement à sa place et les nouvelles places sont prises en une fois : chaque image est produite plus vite.
- **Quand le moteur de dessin se bloque** — Si le moteur de dessin n'avance plus pendant plus de 30 secondes, l'application ne reste plus figée : elle rouvre le moteur graphique et indique qu'il a redémarré.
- **La liste de sortie finale de l'onglet cellulos** — Elle ne montre que les fichiers réellement écrits : les flèches d'attache ont été retirées.
- **Fenêtre de débogage** — L'inspecteur d'entrées montre aussi l'entrée brute que le système a remise à la fenêtre, à côté de ce que l'application a reçu.
- **Passer à un autre calque** — Un passage qui change ce que montre le canevas, comme passer à un autre calque pendant que le calque actif est en solo, attend que l'image du calque visé soit prête ; le calque, ses yeux et l'écran changent alors ensemble — la même règle que la tête de lecture qui attend l'image suivante.
- **Ouvrir un dossier** — Un dossier s'importe exactement comme si les fichiers qu'il contient avaient été choisis ensemble.
- **Aperçu d'une image fixe** — Dans la fenêtre d'importation, la visionneuse et la fenêtre d'export, l'aperçu d'une seule image laisse vide la barre de lecture en dessous. Sa place reste, si bien que l'image ne bouge pas quand on choisit une vidéo.
- **Aperçu d'une série numérotée dans la fenêtre d'importation** — Une image de la série hors de IN/OUT affiche son nom dans la couleur de ce qui est désactivé : elle n'est pas importée. La tête de lecture reste où elle est, comme dans l'aperçu de la fenêtre d'export.
- **Noms et base dans l'onglet cellulos de la fenêtre d'export** — Les lignes et les fichiers de l'onglet cellulos portent le nom de la base de la pile (le cellulo 3 de l'attache libre de A s'appelle A3, et non A+33). Appuyez sur la place « Base » pour choisir le calque qui numérote les cellulos ; base désactivée, c'est le calque d'attache libre le plus haut qui les numérote.
- **Raccourci maintenu** — Sur iPad aussi, un raccourci maintenu (flip, taille du pinceau, annuler, etc.) se répète. La vitesse de répétition suit le réglage clavier de chaque OS ; sur iPad, 30 fois par seconde après 0,5 seconde.
- **VRAM rangée pendant la pause** — Pendant que vous faites une pause, les vides des tuiles de cellulos sont regroupés et les pages vidées sont rendues : moins de VRAM utilisée après avoir effacé ou déplacé une image.
- **Glisser la ligne de fin** — Glissez la ligne de fin jusqu'au bord de la vue : la timeline, la X-sheet et le conte défilent avec elle.
- **Glisser une grande boîte de transformation** — Pendant qu'on glisse une grande boîte de transformation sur plusieurs images, un seul redessin s'exécute à la fois et ceux déjà dépassés sont sautés : moins de blocages, et moins de mémoire.

## Corrections

- Le son exporté omettait les filtres d'un calque, comme son égaliseur.
- La fenêtre d'importation demandait s'il fallait adapter la fréquence d'images d'une vidéo même décochée, qui n'était donc pas importée.
- Sur Android, l'application redémarrait quand un clavier sortait de veille, ou quand le réglage d'écran HDR, de DeX ou de texte en gras changeait.
- Sur Android, l'application s'arrêtait quand le sélecteur d'enregistrement ou d'ouverture la recouvrait, ou en revenant à l'accueil pendant la lecture.
- Dans l'onglet cellulos de la fenêtre d'export, le papier était posé sans l'effet de transformation même avec les effets de calque activés. Les lignes se placent maintenant comme dans les onglets vidéo et image.
- Pendant qu'une sélection était déplacée ou transformée, ses pointillés bougeaient à part de l'image à l'écran, et une sélection validée à une position fractionnaire tombait à un pixel de son image. Les pointillés et la sélection suivent maintenant l'endroit où l'image est dessinée.
- Sur Android, iPad et Mac, annuler le sélecteur de dossier affichait un avis disant que Google Drive ne peut pas remettre de dossier. Annuler n'affiche plus rien.
- Dans les fenêtres à plusieurs boutons côte à côte, comme celle de la fréquence d'images d'une vidéo, les libellés longs (en japonais notamment) se coupaient sur deux ou trois lignes. La fenêtre s'élargit maintenant jusqu'à ce que chaque libellé tienne sur une ligne, dans la limite de l'écran.
- En faisant défiler vite la timeline à la verticale, les images d'une ligne (barres de cellulos, dialogues, pastilles d'onde) se dessinaient une ligne en retard sur leurs étiquettes, ou manquaient, pendant une ou deux images. Même quand l'image n'est pas encore prête, la place d'un bloc et ses poignées se dessinent dans la même image que les étiquettes.
- Faire glisser la poignée d'une clé sur un graphe de piste (le graphe de vitesse, entre autres) la faisait rapetisser dès le premier pas. Elle reste maintenant grande tant qu'on la tient.
- Survoler à la souris les boutons d'une ligne de calque de la timeline, comme l'œil et le cadenas, n'affichait aucun survol. Les boutons à simple contour, comme la puce du mode de fusion, affichent maintenant eux aussi leur survol.
- Sur Android, par exemple sur une Galaxy Tab, le japonais (kana) saisi dans l'outil Texte depuis un clavier physique sortait en lettres latines. L'outil utilise maintenant la méthode de saisie de l'appareil telle quelle, comme les autres champs de texte.
- À une échelle d'affichage de 90 %, en faisant défiler vite la timeline à la verticale, les poignées d'angle des blocs d'une ligne qui venait d'entrer se dessinaient pâles pendant une ou deux images.
- Sur Android, par exemple sur une Galaxy Tab, importer depuis Google Drive des images nommées par un simple numéro (0001, 0002) donnait au calque un autre nom que celui de l'image. Le calque prend maintenant le nom de l'image choisie.
- Chaque enregistrement faisait grossir le fichier de ce que l'enregistrement précédent avait laissé.
- Dans un dock au repos, les rangées d'extrémité du curseur de la barre de défilement verticale de la barre des calques apparaissaient d'une autre couleur que pendant le mouvement (à une échelle d'interface fractionnaire comme 0,9).
