## Nouveautés de cette version

## Changé grâce à vos retours

Suite à un retour demandant d'ouvrir une feuille de temps numérique (XDTS) avec ses dessins, nous avons revu l'ouverture comme l'export.

- **Ouvrez les feuilles de temps numériques (XDTS et TDTS)** — Importées avec vos dessins, elles placent tout sur la timeline : durée du plan, dialogues, mouvements de caméra et transitions. Elles s'appliquent aussi à un plan existant.
- **Les feuilles de temps exportées portent la caméra et les transitions** — Les XDTS et TDTS exportés contiennent maintenant les mouvements du calque caméra et les transitions du plan (F.I, F.O, O.L). Le TDTS contient aussi le mémo de la feuille.
- **Un XDTS exporté s'ouvre correctement dans la feuille de temps numérique de Toei Animation** — PAN et les autres indications y portent leur nom. Une indication avec un début et une fin nommés s'affichait comme un fondu, et les cases de dialogue vides imprimaient « SYMBOL_NULL_CELL ».
- **L'onglet « Cellulos » devient « Cellulos · Feuille de temps »** — L'onglet de la fenêtre d'export nomme aussi la feuille de temps, pour trouver plus facilement l'export XDTS et TDTS. Son contenu n'a pas changé.
  ![Maintenant](export-tabs.png)

Suite à un retour demandant qu’un calque attaché s’affiche dans une couleur à lui, nous avons créé la couleur du calque.

- **Couleur du calque** — Affiche un calque en deux couleurs : le noir dans sa couleur du calque, le blanc dans sa couleur secondaire, sans changer le dessin. Elle s’active depuis la pilule « Calque » de la timeline, et les deux couleurs que vous utilisez souvent se gardent en préréglage pour les appliquer d’un coup. Les préréglages s’échangent en fichiers (.anipreset).

Suite à un retour demandant de coller une image copiée dans un autre logiciel, l'application partage maintenant le presse-papiers avec les autres.

- **Collez une image copiée dans un autre logiciel** — Une capture d'écran, ou une image copiée dans une autre application, se colle en nouveau calque au-dessus de celui choisi. « Ouvrir un fichier » › « Presse-papiers » l'ouvre aussi. Une image copiée dans l'application se colle aussi dans les autres logiciels. Avant, seul ce qui était copié dans l'application se collait.

Suite à un retour sur des traits saccadés, nous avons changé deux choses.

- **Correction de l'espacement des pinceaux** — Avant, les petits pinceaux étaient plus espacés que le réglage (un pinceau de 20 px réglé à 1 % était en réalité à 5 %). Toutes les tailles suivent maintenant exactement l'espacement choisi.
- **Espacement par défaut abaissé de 5 % à 1 %** — Cela concerne les pinceaux ordinaires ; les pinceaux texturés, comme les crayons, restent à 5 %. L'espacement minimal passe aussi de 1 % à 0,1 %.

Suite à un retour sur le nombre de dessins affichés en pelure d'oignon, nous avons revu le réglage de départ et le panneau.

- **La pelure d'oignon montre quatre dessins de chaque côté dès le départ** — Avant, elle n'en montrait qu'un avant et un après. Elle en montre maintenant quatre avant et quatre après, plus pâles en s'éloignant. Les réglages que vous avez déjà modifiés restent tels quels. Le nombre de dessins, leurs couleurs et leur opacité se règlent dans le panneau « Pelure d'oignon ». Dans la disposition de départ, le bouton « Pelure d'oignon » de la barre de droite l'ouvre.
- **Les barres se saisissent sur un téléphone tenu à la verticale** — Celles du panneau « Pelure d'oignon » y étaient trop étroites. Elles sont maintenant assez larges.

Suite à un retour sur les boutons − et + de la taille du pinceau, dont on ne savait pas ce qu'ils suivent, nous l'avons indiqué sur les boutons.

- **Les boutons − et + de la taille du pinceau disent ce qu'ils suivent** — Survolez un bouton, ou appuyez longuement dessus : l'infobulle indique qu'il suit les tailles du panneau « Taille de l'outil ». L'ordre des tailles n'a pas changé.

Suite à un retour sur l'application Android de notre site, qui ne s'ouvrait pas, nous avons remplacé le fichier.

- **L'application Android de notre site a été remplacée (19 décembre)** — Le premier fichier 1.0.0 mis en ligne affichait, à la place de l'application, une invitation à l'obtenir sur Google Play. Si vous avez ce fichier, téléchargez-le à nouveau et installez-le par-dessus, sans désinstaller l'ancien.

## Nouveau

- **Masques** — Tracez une forme sur un calque : seule l'image à l'intérieur s'affiche. Ajoutez « Masque » depuis le menu « Effets » › « Vidéo » › « Incrustations », choisissez le « Type de forme » (Rectangle, Ellipse, Polygone régulier, Polygone ou Lasso), appuyez sur « Tracer » et dessinez sur le canevas. « Contour progressif du masque » adoucit le bord ; « Extension du masque », « Opacité du masque » et « Inversé » se règlent aussi. Un calque peut en porter plusieurs, combinés par leur « Mode » (Addition, Soustraction, Intersection), et les animer par des clés. L'export Script AE les écrit comme des masques After Effects.
  ![L'image d'un calque](mask-before.png)
  ![Une ellipse tracée dessus, au bord adouci](mask.png)
- **Caches par piste** — Affichez un calque à travers la forme de l'image d'un autre. Dans la timeline, appuyez sur le bouton « Cache par piste » du calque et choisissez celui qui prête sa forme, ou faites glisser le bouton jusqu'à lui. Découpez selon ce qui est dessiné (« Découper par alpha ») ou selon la luminosité (« Découper par luminance »), et « Inverser » si besoin. Le calque qui prête sa forme peut être masqué. L'export Script AE l'écrit comme un cache par piste After Effects.
  ![Le calque qui prête sa forme](matte-shape.png)
  ![Le calque à afficher à travers](matte-picture.png)
  ![Avec le cache par piste](matte.png)
- **Séparer des plans dans un nouveau projet** — Le menu « Plan » propose maintenant « Séparer les plans dans un nouveau projet (tous en un) » et « Séparer les plans en nouveaux projets (un par plan) ». Les plans choisis (ou le plan courant si aucun ne l'est) sont copiés dans un nouveau projet, dans un nouvel onglet, et le projet d'origine reste tel quel. Les lignes SE, les transitions et les effets de piste qui jouent sur ces plans les suivent pour cette durée, et des plans liés séparés ensemble restent liés. Un plan relié au précédent par un O.L garde cette longueur vide devant lui. Le nouveau projet reprend la cadence, la taille de la caméra, l'en-tête de la feuille et les autres réglages de l'original, et les projets séparés plan par plan portent le nom de leur plan.
  ![Le menu « Plan »](cut-split.png)
- **Préréglages d'effets** — Les effets que vous utilisez souvent ensemble se gardent sous un nom et se posent d'un coup. Choisissez les en-têtes des effets sur la timeline, ouvrez le menu « Effets » › « Préréglages » › « Gérer les préréglages » et appuyez sur « Ajouter un préréglage des effets choisis » ; ensuite, appuyer sur son nom dans « Préréglages » les pose sur la ligne courante. Dans la même fenêtre, chaque préréglage a ses propres boutons pour le renommer, l'exporter en fichier (.anipreset) et le supprimer, et glisser les réordonne. « Importer un fichier… » fait entrer un fichier exporté. Les préréglages restent sur cet appareil et servent dans tous les projets.
- **Une « Opacité de l'effet » pour chaque effet** — Luminosité et contraste, Teinte/Saturation, Flou gaussien, Flou directionnel, Flou radial, Flou objectif appareil photo et Masquage linéaire par couleur ont maintenant, en dernier réglage, une « Opacité de l'effet ». À 100 %, l'effet est tel qu'avant ; plus elle baisse, plus l'image d'avant l'effet s'y mêle. Elle accepte des clés, et l'export Script AE écrit la même valeur. Les fichiers déjà faits s'ouvrent avec le même aspect.
  ![100 %](effect-opacity-100.png)
  ![50 %](effect-opacity-50.png)
  ![0 %](effect-opacity-0.png)
- **Un « Border Type » pour le bord des flous** — La case « Répéter les pixels du contour » de Flou gaussien et de Flou objectif appareil photo devient un « Border Type » à quatre choix, que Flou directionnel et Flou radial ont aussi. Ce qui est hors du papier se lit comme vide (Black), comme le pixel du bord étiré (Replicate), comme un miroir (Reflect) ou comme le côté opposé (Wrap Around). Dans les fichiers déjà faits, une case cochée s'ouvre en Replicate et une case décochée en Black. Ce qu'After Effects n'a pas s'exporte au plus proche, et la fin de l'export dit sur quel calque.
  ![Black](border-type-black.png)
  ![Replicate](border-type-replicate.png)
  ![Reflect](border-type-reflect.png)
  ![Wrap Around](border-type-wrap-around.png)
- **La feuille de temps en fichier TDTS** — « Format de la feuille de temps », dans l'onglet « Cellulos · Feuille de temps » de la fenêtre d'export, propose maintenant « TDTS ». Là où le XDTS fait deux fichiers, un pour ACTION et un pour CELL, le TDTS tient les deux en un seul, avec les dialogues, les mouvements de caméra, les numéros cerclés et les BOOK. Un groupe de plans liés sort en un fichier avec une feuille par plan. DF, FOG, Blur, S.I et les indications que vous avez créées ne s'écrivent pas dans les mouvements de caméra. La feuille a toujours au moins les cellulos A à G, deux colonnes SE et deux colonnes caméra ; l'épisode, son titre et l'artiste s'écrivent dans leurs cases. L'aperçu permet de tourner les feuilles des plans liés.
  ![Le format de la feuille de temps dans la fenêtre d'exportation](export-tdts.png)
- **Ajoutez votre feuille à un TDTS reçu, dans un onglet** — Avec « Format de la feuille de temps » sur « TDTS », choisissez « Nouvel onglet » : votre feuille de temps entre dans celle du même plan du fichier reçu, dans un nouvel onglet qui porte l'étiquette choisie. Son contenu reste tel quel, et le résultat s'enregistre dans un nouveau fichier, jamais par-dessus le fichier reçu. Si un onglet de ce nom existe déjà, l'application demande s'il faut le remplacer ou en ajouter un autre.
- **Les lettres de l'étiquette à la fin du nom de fichier** — Dans « Nommage », à l'onglet « Cellulos · Feuille de temps » de la fenêtre d'export, réglez « Suffixe » sur « Étiquette » : chaque correction reçoit ses lettres. Le LO sort en A1.png, sa correction par la mise en scène en A1e.png. Au départ, rien ne change : c'est le suffixe que vous saisissez qui s'applique.
- **Une « Intensité » pour les blocs Direction** — Les blocs Blur, DF, FOG et S.I d'un calque Direction peuvent recevoir une « Intensité » (Faible, Moyenne ou Forte). Elle s'écrit après le nom sur le bloc de la timeline et sur la feuille de temps (papier et XDTS), dans la langue de la feuille, comme « DF(強) » ; sans intensité, seul le nom s'écrit, comme avant. Des blocs d'intensités différentes sont des dessins différents. La liste d'indications d'un nouveau projet contient Blur et ne contient plus PAN UP, PAN DOWN ni 回転 (les projets déjà faits gardent leur liste, et le 回転 qu'une caméra qui tourne écrit sur la feuille reste).
  ![Un bloc DF réglé sur fort](direction-strength.png)
- **La feuille de conte suit la tête de lecture** — Le panneau « Feuille de conte » tourne à la page de la case où se trouve la tête de lecture et couvre le nom de plan et la durée de cette case d'une légère couleur d'accent, comme la feuille de temps pour sa ligne courante (l'image reste dégagée). C'est aussi le cas en lecture. Le panneau « Feuille de temps » fonctionne maintenant de la même façon et suit aussi hors lecture. Tous deux ne bougent que lorsque la tête de lecture passe à une autre page ou à un autre plan : faire défiler une autre page en lecture n'est plus annulé aussitôt.
  ![Le nom de plan et la durée de la case de la tête de lecture, en couleur d'accent](conte-playhead.png)
- **Le PSD dans « Enregistrer sous »** — Les formats d'image de « Enregistrer sous » sont maintenant ceux de l'onglet « Image » de la fenêtre d'export : une image s'enregistre donc aussi en PSD. Le PSD garde les lignes de l'image en calques séparés, et ce qu'il n'a pas pu contenir est signalé après l'enregistrement.
- **Les touches des modificateurs d'outil se changent** — La fenêtre « Raccourcis clavier » liste maintenant, sous « Canevas » › « Outils » › « Modificateurs d'outil », « Contraindre (un sens · 45° · proportions) », « Ajouter à la sélection », « Soustraire de la sélection », « Redimensionner depuis le coin opposé », « Dessiner depuis le centre » et « Saisir le cadre du texte pendant la saisie », et tous les outils suivent les touches choisies là. Une touche tenue avant d'appuyer appartient au canevas (déplacer, pivoter, pipette) ; une touche enfoncée pendant le glisser appartient à l'outil. Dans « Base TVPaint », Alt déplace donc le canevas même avec un outil de sélection, de déplacement ou de forme, et dans les autres préréglages on soustrait d'une sélection en appuyant sur Alt une fois le glisser commencé (« Base TVPaint » n'a pas de touche pour soustraire).
  ![Les modificateurs d'outil dans la fenêtre des raccourcis clavier](tool-modifiers.png)
- **Le « Glissement à 1 doigt » se choisit dès le premier lancement** — La fenêtre « Premiers réglages » du premier lancement se termine maintenant par « Glissement à 1 doigt », sous « Toucher sur le canevas ». Choisissez-y « Dessin au toucher » pour dessiner tout de suite au doigt, sans stylet. Sa valeur de départ reste « Feuilleter (images / calques) », et se change ensuite dans les Préférences, sous « Saisie ».
- **Essayez votre stylet dès le premier lancement** — La fenêtre « Premiers réglages » du premier lancement a maintenant une feuille où dessiner. Modifiez « Réponse à la pression » à côté, et le trait suivant montre la différence. Sous Windows, on y choisit aussi le « Service tablette » : si le stylet ne donne pas de pression, essayez « Wintab ». Ce que vous dessinez sur la feuille disparaît à la fermeture de la fenêtre, et les deux réglages se changent ensuite dans les Préférences, sous « Saisie ».
- **Un dessin illisible est signalé, et relu** — Quand un dessin enregistré ne se lit pas (son fichier a été supprimé, ou un autre programme le tient), « Dessin non lu » et leur nombre s'affichent au bas du canevas, et l'application relit jusqu'à y arriver. Dessiner sur un tel dessin ouvre une fenêtre où choisir entre « Relire », « Charger l'enregistré », « Depuis l'historique », « Réinitialiser » et « Annuler ». Pendant un export, vous choisissez entre « Relire » et « Exporter sans lui », et ce qui manque est dit à la fin.
- **Une vidéo illisible dit aussi pourquoi** — Quand le fichier d'une vidéo placée a disparu, ou que cet appareil ne peut pas l'ouvrir, le bloc de sa ligne devient rouge et le canevas dit pourquoi. L'export demande s'il faut la relire ou continuer sans elle. Ouverte dans le panneau « Visionneuse », elle indique son format et en quoi la convertir. Avant, elle s'affichait vide et s'exportait ainsi, sans un mot.
- **Ouvrir un .anicel par double-clic dans l'Explorateur Windows** — Avec l'Anicel du Microsoft Store, double-cliquer sur un fichier .anicel dans l'Explorateur l'ouvre désormais (dans la fenêtre déjà ouverte, s'il y en a une). Les PC ARM64 reçoivent maintenant une application faite pour ARM64.

## Améliorations

- **« Taille de l'interface » a un nouveau 100 %, plus petit** — L'ancien 100 % était trop grand : l'ancien 80 % devient 100 %. Un appareil resté à 100 % affiche une interface plus petite ; un appareil réglé sur une autre valeur passe à celle qui est la plus proche de la taille affichée (80 % → 100 %, 70 % → 90 %). À la première installation, un téléphone commence à 70 % et les autres appareils à 100 %. Le réglage se trouve dans « Préférences », sous « Affichage ».
- **Le menu « Effets » rangé comme After Effects** — Le menu « Effets » tient maintenant en trois lignes, « Préréglages », « Audio » et « Vidéo », qui s'ouvrent au survol. « Vidéo » suit les catégories et les noms d'After Effects (Flou & Netteté, Correction colorimétrique, Incrustations, Texte), avec les modules installés sur cet appareil à la fin.
  ![Avant](effects-menu-before.png)
  ![Maintenant](effects-menu.png)
- **« Masquage par couleur » devient « Masquage linéaire par couleur »** — Son nom et son fonctionnement suivent maintenant le Masquage linéaire par couleur d'After Effects. Il retire le bleu dès qu'on le pose, et a une « Opacité de l'effet » à la place de sa « Quantité ». Ceux des fichiers faits avec la 1.0.0 s'ouvrent avec le même aspect. À l'inverse, un fichier enregistré par cette version et ouvert dans la 1.0.0 ne perd que la lecture de cet effet, et s'ouvre en lecture seule.
- **V pour la ligne depuis le dernier trait** — Dans tous les préréglages de raccourcis, « Ligne depuis le dernier trait (maintenir) » passe de Z à V : elle ne se déclenche plus par erreur quand on enchaîne les Ctrl+Z. « Tampon », qui avait V, n'a plus de touche au départ et peut en recevoir une dans la fenêtre « Raccourcis clavier ».
- **Un nombre pour le « Décalage » d'un son** — Chaque son lié de la fenêtre « Modifier le SE » a maintenant un champ « Décalage », à régler en glissant ou en tapant, en images ou en secondes et koma. Le bloc de la timeline bouge en même temps. L'aperçu où l'on faisait glisser une bande de la forme d'onde a disparu.
  ![Un son lié dans la fenêtre « Modifier le SE »](sound-offset.png)
- **Le menu de la règle s'ouvre par double-clic sur une même case** — Pour que rester appuyé sur la règle ne fasse plus surgir de menu, le sien s'ouvre par un clic droit ou en appuyant deux fois sur la même case (sur une case avec un marqueur, cela ouvre toujours le marqueur). Les autres menus ouverts par un appui long ne viennent que si l'on reste sur la case appuyée : pas en glissant sur la voisine, en s'arrêtant après un défilement, ni en zoomant à deux doigts.
- **Les plans se collent et se dupliquent tels que choisis** — Coller ou dupliquer plusieurs plans garde les images vides choisies entre eux et à leurs extrémités, les plans liés choisis ensemble restent liés même dans un autre projet, et les repères du plan suivent. Avant, les images vides disparaissaient et les plans se touchaient, les liens se défaisaient et les repères manquaient. « Convertir en plan lié » reprend aussi les repères, l'étiquette de couleur, la feuille et l'équipe de l'original.
- **Couper et copier une plage prend tout ce qu'elle contient** — Les clés de caméra et les transitions (O.L, F.I, F.O) d'une plage sont maintenant coupées et copiées aussi, et collées avec le même espacement. Une plage qui n'a que des clés fonctionne, comme une plage commencée sur la ligne de la caméra. Avant, seule la suppression les prenait ; couper et copier étaient estompés ou les oubliaient.
- **Les panneaux « Effets » et « Finition » ont leur propre bouton** — Dans la disposition de départ, « Effets » et « Finition » quittent le bouton « Pelure d'oignon » de la barre de droite et se tiennent sous « Taille de l'outil » sur la barre de gauche, chacun avec son bouton, et « Chronomètre » passe au bouton de « Feuille de temps » et « Feuille de conte ». Une disposition enregistrée reste telle quelle.
  ![De haut en bas : « Taille de l'outil », « Effets », « Finition »](left-rail.png)
- **« Bibliothèque d'outils » plus étroite** — Le panneau peut se réduire jusqu'à ne montrer que les images des groupes et les pointes des pinceaux. Les groupes et les pinceaux rétrécissent ensemble, et un nom coupé se lit en entier dans son infobulle. Avant, il fallait défiler de côté dès que le panneau était réduit de moitié environ.
  ![Au départ](library-wide.png)
  ![Au plus étroit](library-narrow.png)
- **Les barres de gauche et de droite se réduisent à la même largeur** — Avant, une barre contenant « Réglages de l'outil » s'arrêtait à une certaine largeur : celle de gauche ne pouvait pas être réduite dans la disposition de départ. Toutes se réduisent maintenant autant, et les réglages qui ne tiennent pas défilent de côté.
- **Le panneau du bas s'ouvre au tiers de la fenêtre** — Au premier lancement, ce panneau, où se trouve la timeline, montait jusqu'à la moitié de la fenêtre. Si vous avez déjà changé sa hauteur, elle ne bouge pas.
- **Les deux boutons de « Réglages de l'outil » tout en bas** — « Rétablir les réglages initiaux du pinceau » et « Détails du pinceau » sortent du menu ⋮ et se tiennent en boutons sous les réglages.
  ![Maintenant](tool-settings-buttons.png)
- **Dessin et lecture plus légers** — L'écran accroche moins longtemps au premier trait après le lancement, et on attend moins quand le stylet se lève. Les plans où la caméra zoome ou bouge se lisent aussi plus légèrement. Choisir une ligne ou une image ne redessine que ce qui change, pas toute la timeline ni tout le panneau Conte, et entrer dans un plan pour la première fois accroche moins pour calculer sa barre de lecture prête.
- **Les grands Flous gaussiens sont plus rapides** — Avant, plus le flou était grand, plus le calcul était long. Les grandes valeurs se calculent maintenant bien plus vite (Surface Pro 11, canevas de 2340×1654, flou de 500 : 0,19 s → 0,03 s).
- **L'application reste utilisable pendant le calcul d'un grand flou d'objectif** — Flou objectif appareil photo se calcule maintenant par petites parts : un grand rayon ne fige plus l'application. L'image d'avant reste affichée jusqu'à la fin.
- **Moins de mémoire en faisant glisser la valeur d'un effet** — Faire glisser longtemps la valeur d'un flou ou d'un autre effet laissait en mémoire une image de chaque valeur traversée ; seule celle de la valeur courante est maintenant gardée.
- **L'export Script AE dit ce qu'il a laissé de côté** — Ce qui n'a pas pu passer dans After Effects, comme les plug-ins, les numéros de cellulo et l'écrêtage d'un calque, et les modes de fusion remplacés par le plus proche, est signalé avec le nom du calque à la fin de l'export.
- **Les fenêtres se ferment dès l'appui au-dehors** — Appuyer hors d'une fenêtre ou d'une liste de boutons la ferme aussitôt, et un glisser commencé au-dehors aussi. La fenêtre d'export s'ouvre sur l'onglet que vous aviez en dernier.
- **Un seul bouton pour chercher par touche dans « Raccourcis clavier »** — La recherche par touche tient maintenant en un bouton à côté du champ de recherche : la touche cherchée y est écrite, et appuyer dessus la retire. Les noms des actions gardent assez de place pour ne pas se plier sur plusieurs lignes, et la liste défile de côté quand la fenêtre de l'application est étroite.
- **Sur iPhone, iPad et Mac, les demandes d'accès dans les cinq langues de l'application** — Le texte qui demande l'accès au micro, à la caméra ou aux photos suit maintenant la langue de l'appareil, en japonais, coréen, anglais, français ou chinois simplifié. Il n'était qu'en anglais.
- **Le menu en haut de l'écran du Mac dans la langue de l'application, réduit à « Anicel »** — Il contient Préférences, Masquer et Quitter, dans la langue de l'application. Le reste se trouve dans les menus et raccourcis de l'application ; pour réduire la fenêtre ou passer en plein écran, utilisez les boutons de la fenêtre ou de l'application. Il n'était qu'en anglais et proposait des fonctions que l'application n'a pas.
- **Un plug-in qui demande un Anicel plus récent le dit** — Installer un plug-in qui demande un Anicel plus récent que celui-ci indique maintenant à partir de quelle version il fonctionne.
- **Android : appareils 64 bits uniquement** — À partir de la 1.0.1, l'application ne peut plus être installée sur les appareils Android 32 bits.
- **Les fichiers CLIP STUDIO s'ouvrent plus vite** — Un fichier .clip contenant de grandes images s'ouvre en moins de temps, et l'écran se fige moins pendant l'ouverture.
- **Les transformations sont plus légères dans les plans à nombreux calques** — Pendant que vous faites glisser une image avec « Transformation », les calques qui ne bougent pas ne sont dessinés qu'une fois. Dans un plan où beaucoup de calques se superposent, l'image suit la main avec moins de retard.
- **Un seul fichier de préréglage, .anipreset** — Les palettes, raccourcis, papiers de studio et préréglages d'effets exportés sont maintenant tous des fichiers .anipreset. Ouvrez-en un avec « Ouvrir un fichier » ou déposez-le dans l'application : il rejoint la liste de son type. Les fichiers .anipalette, .anishortcut et .anisheet déjà exportés s'ouvrent toujours. Les pinceaux restent en .anibrush.
- **Une image numérotée seule se nomme comme une série** — Même seule, B1.png arrive comme l'image « 1 » du calque « B », et A3e.png comme l'image « 3 » du calque « A » avec l'étiquette « Mise en scène ». Avant, le calque prenait tout le nom du fichier.
- **« Réglages du plan », dans le menu « Plan », devient « Équipe du plan »** — C'est la fenêtre où l'on inscrit qui travaille sur chaque plan ; elle en porte maintenant le nom. « Modifier la note du plan » a été retiré : la note d'un plan s'écrit en appuyant sur la case mémo du panneau « Feuille de temps ».

## Corrections

- Dessiner sur un dessin enregistré qui ne se lit pas un instant ne fait plus perdre l'original. Il était lu comme vide, le premier trait se posait sur rien, et l'original disparaissait.
- Une annulation qui remet plusieurs dessins s'arrête maintenant avant de commencer, et le dit, quand l'un d'eux ne se lit pas. Elle n'en remettait que la moitié, ou laissait un dessin vide.
- Sous Windows, les images TIFF s'importent, s'ouvrent dans la visionneuse et servent de pointe de pinceau. Aucune ne s'ouvrait.
- Sur Android, un film gardé dans le fichier du projet montre maintenant son image. Il restait vide. Les très petits films (64×48 par exemple) s'ouvrent aussi.
- Sur les tablettes Android, le canevas ne s'éteint plus sur une image où beaucoup de pelures d'oignon sont activées. Trop de travail était confié au GPU d'un coup ; il est maintenant réparti.
- Sur Android, un plug-in d'effet que l'appareil ne peut pas construire n'emporte plus le canevas avec lui. La raison pour laquelle il ne peut pas servir est indiquée.
- « Remplissage » lit maintenant un dessin muni d'un plug-in tel que l'écran le montre. Il lisait le dessin d'avant le plug-in, et s'arrêtait ailleurs que sur les lignes visibles.
- Les traits dessinés à la suite sur une image munie d'un plug-in lent apparaissent maintenant au fur et à mesure. Aucun ne se voyait avant que la main s'arrête.
- Sur Galaxy Tab, les flous larges et les grands pinceaux à pointe d'image donnent maintenant le même résultat à chaque fois. Quelques pixels changeaient un peu à chaque nouveau rendu.
- Lire en boucle un plan avec un long film ne ralentit plus. Des images sautaient au bout d'une vingtaine de secondes.
- La vue ne bouge plus quand la paume ou un doigt touche l'écran pendant que vous dessinez au stylet. Elle pouvait glisser, ou passer à une autre image, au milieu d'un trait.
- La tête de lecture et l'image du canevas changent désormais ensemble quand vous changez d'image et pendant la lecture. Dans les panneaux Timeline et Conte, la tête de lecture pouvait devancer un instant l'image.
- Sous Windows, la fenêtre ne se fige plus un instant au début de l'export d'une vidéo (MP4). Elle restait immobile de 0,1 à 0,3 seconde, le temps que l'encodeur démarre.
- La lecture fonctionne aussi avec une feuille de temps, une feuille de conte ou une visionneuse posée dans le dock du bas. Le bouton de lecture s'allumait, mais la lecture restait sur sa première image.
- Sur une image où vous avez créé un dessin puis l'avez lié, les lignes du dessous montrent maintenant tout de suite la bonne image. Celle d'avant restait à l'écran, et seul l'endroit du trait changeait.
- Coller une clé ne pose plus que cette clé sur son image et ne déplace aucune de celles qui suivent. Elles étaient repoussées.
  ![Avant : collée à l’image 5, elle repousse les clés suivantes](key-paste-before.png)
  ![Maintenant : seulement une clé à l’image 5](key-paste.png)
- Tirer fort sur une poignée dans le graphique « Échelle » de la caméra n'arrête plus le canevas ni une exportation. Une échelle passée sous zéro grisait le canevas et coupait l'exportation en route ; elle s'arrête désormais à la plus petite valeur. Les fichiers enregistrés dans cet état s'ouvrent tels quels.
- « Remplacer la référence » et « Actualiser depuis le fichier » sur une ligne de référence s'appliquent maintenant à toutes les lignes liées et s'annulent en une fois. Seule la ligne choisie pointait vers le nouveau fichier, et une actualisation ramenait l'ancienne image.
- Changer une ligne image en animation (ou l'inverse) change maintenant aussi ses calques attachés. Ils gardaient l'ancienne icône et l'ancien type.
- Passer à une autre image par la règle pendant la saisie d'un texte ne trouble plus l'annulation : le texte s'annule sur l'image où il a été saisi. Il s'annulait alors que vous étiez sur l'image d'arrivée.
- Ce que vous validez dans la fenêtre « Modifier le SE » s'annule maintenant en une seule fois. Chaque son demandait une annulation de plus.
- Les lignes choisies restent choisies après avoir fermé un menu ouvert par un clic droit ou un appui long du stylet. La sélection se perdait.
- Appuyer sur une case de la feuille de conte place maintenant sur l'image de cette case. Dans un plan relié par un O.L, on arrivait trop tôt de cette longueur.
- Sur la feuille de conte, l'image d'un plan où la caméra bouge tient maintenant dans la place restante. Elle prenait une rangée de trop et passait à la page suivante. Quand une image large couvre presque toute la colonne « ACTION », le texte passe dessous.
- Quand une réplique continue dans un plan où sa mention (OFF par exemple) change, la feuille de conte ferme la réplique et réécrit le personnage et la mention. La mention manquait à la suite de la réplique.
- Les lettres d'un long bloc SE se posent maintenant toujours sur un koma entier. Elles tombaient entre deux, disparaissaient au bord d'un plan ou croisaient une ligne du papier.
- Avec la pelure d'oignon placée « Au-dessus », ses fantômes passent maintenant aussi par-dessus les étiquettes des SE. Les étiquettes les cachaient.
- Passer au bloc précédent ou suivant fonctionne aussi sur la ligne « ACTION » du panneau Conte. Rien ne se passait ; la tête de lecture et la ligne de fin ne traversent plus non plus le vide au-dessus de cette ligne.
- Glisser avec le stylet ou la souris enfoncés ne fait plus surgir d'infobulles au passage. Chaque case traversée montrait la sienne.
- Garder un doigt ou le stylet sur un bouton, une barre ou une case estompée montre maintenant son infobulle. Le moindre tremblement l'en empêchait.
- Le message qui dit pourquoi un trait ne peut pas se faire s'affiche maintenant au-dessus du pointeur. Il était en bas à droite, sous la main qui tient le stylet.
- Sous Windows, appuyer au stylet sur un bouton qui ouvre une fenêtre de fichiers ne fait plus sonner l'alerte du système. Elle sonnait à chaque ouverture.
- Dans la fenêtre d'export, Entrée appuie maintenant sur le bouton qui a le focus. Rien ne se passait.
- Appuyer sur Entrée avec un nom vide garde la fenêtre ouverte et le curseur dans le champ. La fenêtre « Indication » ne jette plus non plus sans un mot une indication sans nom.
- Tenir Maj dans la fenêtre « Raccourcis clavier » ne la ralentit plus. Toute la fenêtre se redessinait sans cesse tant qu'une touche était tenue.
- Les premiers groupes de pinceaux, la palette et le nouveau projet portent maintenant un nom dans la langue choisie au premier lancement. Ils restaient dans celle de l'appareil.
- Les aperçus et les feuilles gardent leur taille quand il n'y a qu'une image ou qu'une page. La barre du bas apparaissait et disparaissait en parcourant la liste de la fenêtre d'export, ou quand un conte ou une feuille de temps gagnait une page.
- Sur tablette, la fenêtre de débogage ne couvre plus les boutons du bandeau du haut. « Projet » et « Paramètres » ne pouvaient pas s'appuyer. Dans les erreurs et les emplacements de fichiers qu'elle liste, le nom de votre dossier d'utilisateur s'écrit maintenant ~ : une capture d'écran envoyée ne le montre pas.
- Dans un fichier enregistré avec un dossier ou la ligne de la caméra sélectionnés, « Transformation libre » et les commandes qui effacent ou collent des pixels fonctionnent dès l'ouverture. Elles ne faisaient rien tant qu'une ligne avec des dessins n'avait pas été sélectionnée une fois.
- Le flou posé sur un dossier déborde maintenant du papier. Avant, il était coupé net au bord du papier, et même à l'intérieur quand le dossier se trouvait dans un autre dossier portant un effet.
- Un calque portant un Flou objectif appareil photo peut être déplacé ou tourné et garder comme « Calque de la carte de flou » un dossier qui porte un effet. Avant, l'image n'était pas dessinée.
- Quand les dessins suivants de la pelure d'oignon se superposent, le plus proche est maintenant au-dessus. C'était le plus éloigné.
- Un projet récupéré après un enregistrement interrompu n'est plus proposé une fois enregistré. La fenêtre « Projet non enregistré » revenait à chaque lancement.
- Le son d'un MP4 exporté sous Windows est maintenant calé sur l'image dans After Effects. Il était en avance d'environ 0,02 seconde.
- Une ligne transmise par le Script AE garde maintenant l'opacité qu'elle a dans l'application. Une ligne à 50 % ressortait à 25 % dans After Effects.
- Sous Android, l'export d'une vidéo va maintenant jusqu'au bout même quand l'appareil est occupé. Il échouait en route dès que l'encodeur prenait un peu de retard.
- Le son d'une vidéo exportée sous Android est maintenant calé sur l'image. Il arrivait un peu en retard.
- Les noms des « Préférences » se lisent sur un téléphone tenu à la verticale. Ils étaient coupés toutes les quelques lettres.
- Pixelliser ou fusionner un calque qui lit une carte de flou, ou y graver ses effets, garde l'image telle qu'elle s'affichait. Elle changeait quand la carte était un dossier ou se trouvait dans un dossier animé, et la fusion laissait la carte de côté.
- Maintenir Alt pour la Pipette laisse ouvert le cadre « Transformation ». Appuyer sur Alt validait aussitôt la transformation, qu'Échap ne pouvait plus annuler ; changer de fenêtre avec Alt+Tab faisait de même.
- Si un appareil ne parvient pas à dessiner un morceau de l'image juste après que le stylet est levé, ce morceau est redessiné. Il arrivait, rarement, qu'une autre image reste à sa place et soit enregistrée.
- Sous Windows, Annuler agit maintenant aussitôt pendant l'export d'une vidéo dont l'image reste la même. L'export allait jusqu'au bout.
- Après l'annulation d'un export vidéo, l'application ne dit avoir gardé la partie faite que si c'est le cas. Elle le disait même quand il ne restait rien.
- Le panneau du bas ne saute plus la première fois que vous faites glisser sa hauteur. Dans une fenêtre très haute ou très basse, il passait à une autre hauteur dès le début du geste.
- Sous Windows, un MP4 écrit par un logiciel de capture ou de streaming montre maintenant son image à chaque position. Elle se figeait dès qu'on allait au milieu.
- Sous Windows, certains MP4 étaient lus avec moins ou plus d'images qu'ils n'en ont, décalées de deux. Ils sont maintenant lus tels quels.
- Une fenêtre flottante, comme « Détails du pinceau », suit maintenant le curseur quand on la déplace. Elle bougeait moins que lui, et lourdement.
- Un calque déplacé loin par sa « Transformation » dans la timeline se dessine maintenant partout où son image s'affiche. À certains zooms du canevas, le stylet n'y laissait aucun trait.
