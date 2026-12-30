## Nouveautés de cette version

## Changé grâce à vos retours

On nous a dit vouloir se passer des barres de défilement à l'écran : un réglage permet maintenant de les masquer.

- **Vous pouvez masquer les barres de défilement du canevas** — Désactivez « Barres de défilement du canevas » en bas de « Préférences » › « Affichage ». Elles disparaissent du canevas où vous dessinez, et vous pouvez dessiner à leur place. Celles de la visionneuse, de la feuille de temps, de la feuille de conte, de la timeline et du conte restent affichées.
  ![Activées](scrollbars-shown.png)
  ![Désactivées](scrollbars-hidden.png)

On nous a demandé un bouton de réduction sur chaque panneau : les panneaux ont maintenant un bouton qui les replie.

- **Réduisez les panneaux à une seule ligne** — Les panneaux de gauche et de droite ont maintenant, eux aussi, le bouton « Réduire » de la timeline sur leur ligne d'onglets. Il ne laisse que les onglets ; appuyez sur un onglet de la ligne réduite pour rouvrir les panneaux. Ce que vous réduisez le reste au prochain démarrage.
  ![Déplié](panel-open.png)
  ![Le panneau du haut replié](panel-folded.png)

On nous a dit que la courbe de pression avait sa place dans les réglages du pinceau et qu'elle était difficile à régler : nous avons revu son emplacement et son apparence.

- **La courbe de pression se règle dans « Réglages de l'outil »** — Son bouton se trouvait à côté des barres de taille et d'opacité. Il est maintenant au bout des lignes « Taille » et « Opacité » des « Réglages de l'outil ». Ce qui est désactivé est estompé et se règle une fois activé. Le « Mode de fusion » se choisit aussi dans « Réglages de l'outil ». S'il n'apparaît pas pour un pinceau, activez son œil dans « Détails du pinceau ».
  ![Le bouton au bout de la ligne « Taille »](pressure-curve.png)

On nous a demandé de pouvoir placer ailleurs la barre de taille du pinceau : elle se pose maintenant où vous voulez.

- **Placez la barre du pinceau où vous voulez** — Elle ne pouvait se trouver qu'au milieu du bord gauche du canevas ou dans le bandeau du haut. Faites-la maintenant glisser par les points à son extrémité, n'importe où le long des quatre bords du canevas ou à une place libre du bandeau du haut. Près du milieu d'un bord, elle s'y aligne. Pour la masquer, désactivez « Barre du pinceau » dans « Paramètres » › « Panneaux ».

On nous a signalé des traits tremblants même sans stabilisateur : nous avons revu la lecture de la position du stylet.

- **La position du stylet est lue plus finement (Windows)** — Elle était lue au pixel d'écran près. Elle est maintenant lue plus finement qu'un pixel, telle que la tablette la transmet.

On nous a dit que le trait suivait le stylet avec un léger retard : nous lui avons fait un nouveau chemin jusqu'à l'écran.

- **Le trait suit le stylet de plus près (Windows)** — Le trait que vous dessinez va maintenant tout droit à l'écran, sans passer par la fenêtre de l'application. Le premier trait que vous dessinez après un changement d'image apparaît aussi plus vite à l'écran.

On nous a dit qu'il était gênant de ne voir les boutons sous une sélection qu'avec l'outil « Sélection » : ils restent maintenant tant que quelque chose est sélectionné.

- **Les boutons sous une sélection restent avec tous les outils** — Ils n'apparaissaient qu'avec l'outil « Sélection ». Ils restent maintenant quand vous passez au pinceau ou à la gomme : vous pouvez désélectionner ou inverser la sélection sans rechanger d'outil. Avec l'outil « Transformation », ses propres boutons prennent leur place.
  ![Après être passé au pinceau](selection-pill.png)

## Nouveau

- **Lueur diffuse** — Fait briller les parties claires d'une image et les laisse rayonner autour d'elles. Ajoutez « Lueur diffuse » depuis le menu « Effets » › « Vidéo » › « Esthétiques ». Réglez à partir de quelle clarté elle apparaît (« Seuil »), jusqu'où elle s'étend (« Rayon ») et sa force (« Intensité »), ou teintez-la de deux couleurs avec « A et B ». À l'export avec le script AE, ses valeurs passent telles quelles dans la Lueur diffuse d'After Effects. Elle peut s'y étendre un peu autrement.
  ![Avant](glow-before.png)
  ![Avec « Lueur diffuse »](glow.png)
- **Environ 70 nouveaux effets** — « Minimax », « Dilaté-érodé simple » et « Dilaté-érodé répétitif » épaississent ou affinent les traits ; « Volet linéaire », « Volet radial », « Volet en diaphragme en x », « Volet graduel » et « Store vénitien » effacent ou découvrent l'image peu à peu ; « Ombre portée », « Ombre radiale », « Mosaïque », « Estampage » et « Bruit » arrivent aussi. « Plus net » et « Accentuation » rendent l'image plus nette ; « Flou par couches », « Flou composite » et « Médiane » l'adoucissent. « Gamme des dégradés », « Dégradé 4 couleurs », « Damier », « Grille » et « Cercle » dessinent des motifs, « Incrustation Luminance » détoure selon la luminosité et « Unmult » détache l'image d'un fond noir ou blanc. Corrigez les couleurs avec « Niveaux », « Exposition », « Balance des couleurs », « Trichrome », « Inversion », « Noir et blanc » et d'autres, et déformez l'image avec « Quatre coins », « Renflement », « Ondulation », « Onde progressive », « Coordonnées polaires », « Compensation optique », « Dispersion » et d'autres. « Bruit fractal » crée des motifs de nuages, « Déplacement turbulent » brouille l'image selon un tel motif et « Contours rugueux » rend ses bords irréguliers. « Faisceau » et « Ellipse » dessinent un rayon et un anneau, « Couleur de sélection » corrige chaque famille de couleurs à part, « Composite uni » pose une couleur derrière l'image et « Géométrie » la déplace, la tourne et l'incline. Les ondes d'« Ondulation » et d'« Onde progressive » avancent sans aucune clé. Ils sont dans le menu « Effets » › « Vidéo », rangés par catégorie. À l'export avec le script AE, leurs valeurs passent telles quelles dans l'effet d'After Effects le plus proche. Le calcul est celui de l'application : l'aspect peut y être un peu différent.
  ![Avant](effect-none.png)
  ![Minimax](effect-minimax.png)
  ![Ombre portée](effect-drop-shadow.png)
  ![Onde progressive](effect-wave-warp.png)
  ![Mosaïque](effect-mosaic.png)
  ![Store vénitien](effect-venetian-blinds.png)
- **Les dossiers arrivent en groupes** — Chaque dossier ouvert forme un groupe dans la fenêtre d'importation, et ses dessins, sons et feuilles de temps vont dans le plan dont le numéro figure dans le nom du dossier. Si ce plan n'existe pas, il est créé à la taille des cellulos. Pour chaque groupe, vous pouvez corriger le numéro du plan ou choisir plutôt un dossier du plan actuel, un nouveau projet ou les médias. Vous pouvez aussi créer un « Groupe vide » et y faire glisser des lignes. Sous Windows, macOS et Linux, plusieurs dossiers s'ouvrent à la fois.
  ![Deux dossiers de plan ouverts](import-bundles.png)
- **Les mouvements de caméra s'écrivent sur le canevas** — Entre deux clés, vous lisez maintenant « PAN », « T.U », etc., le long du trajet que suit le coin supérieur gauche de la caméra, celui où se trouve le nom de la clé. Une pointe de flèche marque chaque endroit où le trajet atteint une clé et montre dans quel sens il va. Les images exportées avec le travail de caméra portent les mêmes indications.
  ![Une caméra qui va vers la droite](camera-path.png)
- **« Incrustation » affiche le nom du plan et le temps par-dessus l'image** — Dépliez la ligne « Cut » du panneau Conte : « Incrustation » est tout en bas. Activez son fx et trois lignes apparaissent en haut à droite de l'image : le nom du plan avec le numéro de la case du conte, le temps dans le plan et le temps dans tout le film. Elles figurent aussi dans la lecture et dans l'export vidéo. Sur le canevas, vous pouvez faire glisser le tout, changer la taille, « Couleur du texte » et « Couleur de la boîte », et poser des clés.
  ![Les trois lignes en haut à droite](burn-in.png)
- **Envoyez vos exports directement vers une autre application (iPhone, iPad, Android)** — Une fois l'export terminé, appuyez sur « Partager », à côté d'« Exporter », pour transmettre la vidéo ou les images à une autre application. Plusieurs images partent toutes ensemble.
- **Les plug-ins FX peuvent dessiner avec des nombres à virgule** — Jusqu'ici, un plug-in ne calculait qu'en entiers. Il peut désormais utiliser des nombres à virgule et dessiner la même image sur chaque appareil. Un plug-in qui ne fait presque que cela est plus lent. Cela vaut pour les plug-ins créés avec le nouveau SDK.

## Plus rapide

- **Dessiner sur un calque flouté est plus fluide** — Avant, chaque mouvement du pinceau recalculait le flou de toute l'image du calque. Maintenant, seule la partie touchée par le pinceau est recalculée. Sur un calque tourné aussi, seule la partie touchée est redessinée.
- **Dessiner dans un plan aux nombreuses lignes demande moins de travail** — À chaque mouvement du pinceau, toutes les lignes du plan étaient parcourues plusieurs fois. Celles qui n'ont pas changé sont maintenant vérifiées ensemble, en une fois.
- **Le trait prend moins de retard avec le curseur en forme de pinceau (Windows)** — Le contour du curseur était dessiné avec l'écran de l'application, et le trait suivait le stylet avec plus de retard quand d'autres programmes occupaient l'appareil. Le contour se déplace maintenant seul. Cela concerne le « Curseur » réglé sur « Pinceau » dans « Préférences » › « Affichage ».
- **Les flous sont plus rapides** — Sur une image qui n'occupe qu'une partie du cadre, « Flou gaussien » et « Flou directionnel » s'affichent environ deux à trois fois plus vite. « Flou directionnel » est tout aussi accéléré sur une image qui remplit le cadre.
- **Passer d'un plan à l'autre fige moins dans les œuvres aux très nombreux plans** — Plus le plan était loin dans l'œuvre, plus l'écran se figeait quand vous y passiez (Surface Pro 11, vers la fin d'une œuvre de 1 500 plans : 0,11 à 0,16 s). Les derniers plans s'affichent maintenant aussi vite que les premiers.
- **Ajouter ou supprimer un calque fige moins dans les œuvres aux très nombreux plans** — Les arrêts à ce moment-là, ou quand vous l'annuliez, sont passés de 0,05 à 0,14 s à 0,01 à 0,04 s.
- **La timeline saccade moins quand vous la faites défiler horizontalement** — Dans un plan avec beaucoup de lignes et d'images, le défilement horizontal de la timeline était saccadé. Moins de choses sont maintenant recalculées à chaque pas, et il est plus fluide qu'avant.
- **Le panneau Conte est plus léger dans les œuvres aux nombreux plans** — Avec un très grand nombre de plans, l'écran se figeait un instant quand vous supprimiez des plans, annuliez ou zoomiez. Seules les cases visibles sont maintenant préparées, et il se fige moins. L'image s'arrête aussi moins pendant la lecture du conte d'une très longue œuvre.
- **Dans le conte, la fin d'une case ou d'un plan suit votre main avec plus de fluidité quand vous la faites glisser**
- **Les images numérotées s'importent plus vite** — Avant, chaque fichier était lu deux fois. Il n'est plus lu qu'une fois, et les TGA se décodent plus vite (Surface Pro 11, 83 fichiers TGA de 15 Mo chacun : 7 s → 2 s). Les PNG arrivent aussi environ 1,2 à 1,8 fois plus vite.
- **Les PSD aux nombreux calques s'importent plus vite, avec moitié moins de mémoire, voire moins** — Quand un PSD était importé calque par calque, tous les calques étaient décompressés d'un coup, puis découpés un par un. Ils ne sont maintenant décompressés qu'au besoin, et plusieurs sont découpés en même temps. L'export en PSD consomme aussi moins de mémoire.
- **L'écran saccade moins pendant l'ouverture d'un grand .clip** — Pendant les 17 secondes d'ouverture d'un .clip de 194 calques vectoriels, l'écran se figeait environ 4 secondes au total. C'est maintenant 0,2 à 0,4 seconde (Surface Pro 11). L'ouverture dure autant qu'avant.
- **La fenêtre d'export fige moins l'écran** — Les courts arrêts à la première ouverture de la fenêtre d'export après le lancement de l'application, et quand vous appuyiez sur « Image », ont diminué. Les courts arrêts de l'écran pendant un export, quand d'autres programmes occupent l'appareil, ont diminué eux aussi.
- **Les vidéos s'exportent plus vite** — L'export est environ un dixième plus rapide (Surface Pro 11), et l'écran saccade moins pendant ce temps.
- **Les PNG numérotés s'exportent plus vite** — Plusieurs images d'une suite sont traitées à la fois (Surface Pro 11, 24 images lourdes en 1920×1080 : 5 à 6 s → 1,2 à 1,6 s).

## Réactivité du pinceau

Plus le nombre est petit, plus le trait suit votre stylet de près. (1.0.1 → 1.0.2)

**Surface Pro 11 (Windows · ○Hz)**

- Papier blanc : ○ → ○ ms
- Calque flouté : ○ → ○ ms
- Plan aux nombreux calques : ○ → ○ ms

**PC de bureau Windows (○Hz)**

- Papier blanc : ○ → ○ ms
- Calque flouté : ○ → ○ ms
- Plan aux nombreux calques : ○ → ○ ms

**Galaxy Tab ○ (Android · ○Hz)**

- Papier blanc : ○ → ○ ms
- Calque flouté : ○ → ○ ms
- Plan aux nombreux calques : ○ → ○ ms

**iPad ○ (○Hz)**

- Papier blanc : ○ → ○ ms
- Calque flouté : ○ → ○ ms
- Plan aux nombreux calques : ○ → ○ ms

**Mac ○ (○Hz)**

- Papier blanc : ○ → ○ ms
- Calque flouté : ○ → ○ ms
- Plan aux nombreux calques : ○ → ○ ms

Sur chaque appareil, le même trait a été tracé automatiquement et chronométré.

## Améliorations

- **« Correction colorimétrique » et « Métamorphose de couleurs » choisissent ensemble les couleurs qui se ressemblent à l'œil** — Avant, choisir le rouge d'un manteau pouvait changer aussi la peau, et tourner une couleur changeait sa luminosité. Maintenant, les couleurs qui se ressemblent sont choisies ensemble, et une couleur tournée garde sa luminosité. Les mêmes valeurs choisissent une autre étendue : dans les projets faits avec une version précédente, vérifiez « Tolérance » et « Tolérance de teinte ». « Teinte » donne des rouges et des bleus un peu plus sombres et des verts un peu plus clairs, et le « Contour progressif du masque » d'un « Masque » s'étend un peu moins. Là où un « Cache par piste » est réglé sur « Découper par luminance », les rouges et les bleus laissent voir un peu moins, et les verts un peu plus.
- **Les dessins absents de la feuille sont signalés** — À l'importation d'une feuille de temps, un dessin sans cellulo sur la feuille n'est placé sur aucune image. Avant, rien ne le disait. Maintenant, l'application indique combien il y en a et dans quel calque. Les dessins restent dans leurs calques.
- **Les nombres d'une fenêtre se modifient dans leur case** — Avant, appuyer sur une case ouvrait le pavé numérique. Maintenant, vous y tapez, sélectionnez en faisant glisser et effacez comme dans n'importe quel champ de texte. Le crayon à droite de la case ouvre le pavé. La touche Tab passe au nombre suivant. Les tailles du canevas et de la caméra, un nouveau plan, la fréquence d'images, le « Décalage » d'un son et les autres cases fonctionnent toutes ainsi.
- **L'« Échelle » de la caméra est la taille de son cadre** — Avant, le nombre augmentait quand vous réduisiez le cadre. Maintenant, un cadre plus petit a un nombre plus petit, comme la transformation de tout autre calque. Les fichiers déjà créés s'ouvrent avec la même image qu'avant.
- **Un mouvement de caméra qui se poursuit s'écrit une seule fois** — Quand le même mouvement continue à travers une clé, le texte fixe de la colonne mémo de la feuille de temps et celui de la feuille de conte l'écrivent d'un seul tenant, « A~C T.U ». Sans clé entre les deux, c'est « A-B T.U », comme avant. Un panoramique qui va puis revient et une rotation qui repart dans l'autre sens s'écrivent en deux.
- **Les appuis rapides comptent tous** — Quand l'écran était lent, appuyer vite plusieurs fois sur + et − ou sur les boutons de page pouvait en perdre quelques-uns. Chaque appui compte maintenant.
- **« Remplir au-delà du canevas » remplit aussi ce que rien ne ferme** — Avant, une zone que rien ne fermait hors du canevas était refusée avec un message. Maintenant, elle est remplie jusqu'au bord du fond qui entoure le canevas.
- **Ce qui n'a pas trouvé de place au collage est signalé** — Si vous copiez plusieurs lignes et les collez trop bas, ou si vous collez des clés d'une ligne que ce plan n'a pas, ce qui n'a pas de place est laissé de côté. Avant, rien ne le disait. Maintenant, l'application indique combien d'éléments n'ont pas été collés.
- **« Convertir en plan lié » montre tout ce qui change** — Avant, seuls les dessins et les effets remplacés étaient listés. Maintenant, les réglages de calque, comme le mode de fusion et l'opacité, et les clés figurent aussi dans la fenêtre, avant la conversion.
- **Vous pouvez enregistrer même si un dessin est illisible** — Un seul dessin endommagé ou illisible bloquait tout l'enregistrement. L'application indique maintenant de quel dessin il s'agit, et vous choisissez de le relire, d'enregistrer sans lui ou d'annuler. Un dessin laissé de côté est réessayé au prochain enregistrement. La sauvegarde auto le laisse de côté et vous prévient ensuite.
- **Vous êtes prévenu quand les données d'un dessin ont changé depuis l'enregistrement** — Un disque défaillant ou une copie mal faite peut altérer un dessin dans le fichier de projet. Il s'affichait altéré, sans aucun avertissement. Le canevas indique maintenant « Dessin altéré » : appuyez dessus pour le garder tel quel, le restaurer depuis l'historique ou le réinitialiser.
- **Sélectionnez une plage sur la ligne « ACTION » du panneau Conte** — Supprimez, copiez ou coupez d'un coup les textes de plusieurs cases, et collez-les sur d'autres. Faites glisser les textes sélectionnés pour les échanger avec ceux d'autres cases. Les dessins et la durée des cases ne changent pas.
- **Sur la feuille de conte, touchez un numéro de plan ou une durée pour aller à ce plan** — Il fallait auparavant toucher son dessin.
- **Les dessins des lignes désactivées figurent aussi dans la liste** — Dans l'onglet « Cellulos · Feuille de temps » de la fenêtre d'export, il fallait activer une ligne pour voir ses dessins. Ils sont maintenant là dès le départ, désactivés : vous voyez ce que contient une ligne avant de l'activer, et vous pouvez n'activer qu'un seul dessin.
- **Déplacez un panneau par son bouton** — Il fallait saisir la fine bande au-dessus du bouton. Faites maintenant glisser directement un bouton d'une bande latérale ou l'onglet d'un panneau. Si vous relâchez à l'intérieur du bouton, il est pressé, comme avant.
- **Les projets s'ouvrent avec tout le papier ajusté à l'écran** — Le papier s'ouvrait à sa taille réelle dans le coin supérieur gauche du canevas, et d'un grand papier on ne voyait qu'un côté. Il s'ouvre maintenant comme si vous aviez choisi « Ajuster à la fenêtre ». Tant que vous n'avez pas appuyé sur le canevas, il est réajusté quand vous redimensionnez la fenêtre ou ouvrez et fermez des panneaux ; ensuite, la vue reste où vous l'avez laissée.
- **Les groupes de boutons se détachent nettement** — Seuls de fins traits séparaient les boutons dans les bandes de gauche et de droite et le bandeau du haut. Chaque groupe repose maintenant sur son propre fond en forme de pilule.
  ![Avant](strips-before.png)
  ![Maintenant](strips.png)
- **Les bandes perdent leur fond et les boutons flottent sur le canevas** — Des bandes occupaient la gauche, la droite et le haut de la fenêtre. Seuls les groupes de boutons restent maintenant sur le canevas : celui-ci s'étend jusqu'aux bords de la fenêtre, et vous pouvez dessiner entre les groupes. Si vous préférez les bandes, activez « Fond des barres d'outils » dans « Préférences » › « Affichage ».
  ![Au départ](strips-alone.png)
  ![Avec « Fond des barres d'outils » activé](strips-ground.png)
- **Les boutons activés se voient d'un coup d'œil** — Seule la couleur de l'icône changeait. Dans les bandes de gauche et de droite et le bandeau du haut, un bouton activé est maintenant un cercle rempli de la couleur d'accentuation.
- **Une interface plus plate et plus nette, sans contours** — Les traits qui entouraient les groupes de boutons sur le canevas, le panneau du bas et les pastilles de couleur ont disparu.
- **Les barres à quelques valeurs sont plus simples** — Les barres qui n'offrent que peu de valeurs, comme « Déplier » et « Colmatage » du « Remplissage », n'ont plus les boutons ＋ － ni le crayon. Faites glisser la barre ou tournez la molette de la souris.
- **Le bouton Nouveau calque demande le type** — Il créait aussitôt un calque d'animation, et les autres types se trouvaient derrière la flèche à côté. Il ouvre maintenant la liste des calques à ajouter, et la flèche a disparu. Le raccourci en crée toujours un aussitôt.
  ![La liste qui s'ouvre](add-layer.png)
- **Les boutons de lecture se placent en colonne, à gauche du panneau** — Ils partageaient la ligne de boutons en haut de la timeline et du panneau Conte, et sur un écran étroit on ne voyait que quelques-uns des autres boutons. Ils sont maintenant au bord gauche, et la ligne du haut laisse voir davantage de boutons. La vitesse de lecture et « Afficher en feuille d'exposition » se trouvent sur la ligne d'onglets du bas, à gauche de « Réduire ».
  ![Le bord gauche de la timeline](playback-buttons.png)
- **Griffonner n'écrit que dans le champ en cours de saisie (iPad)** — Une écriture manuscrite était recherchée à chaque contact de l'Apple Pencil, même sur le canevas et les boutons. Maintenant, touchez un champ pour l'ouvrir, puis écrivez-y à la main.
- **Les traits rapides sont reliés par des courbes** — Quand le stylet va très vite, les positions lues sont éloignées et le trait pouvait paraître anguleux. Elles sont maintenant reliées par des courbes, comme dans CLIP STUDIO PAINT. L'option est activée dès le départ ; « Courber les traits rapides » dans « Préférences » › « Saisie » permet de la désactiver.
- **Les signaux de la tablette peuvent être lus directement (Windows, expérimental)** — Activez « Lire directement les signaux de la tablette » dans « Préférences » › « Saisie » : les signaux sont lus avant que le pilote ne les lisse, et le trait peut suivre le stylet plus vite. À la première activation, une quinzaine de traits restent comme avant, le temps de trouver comment lire la tablette ; si elle ne peut pas être lue, rien ne change. Désactivez l'option si le trait dévie ou si la pression est anormale. Elle est désactivée au départ.
- **Les pointes de pinceau faites de grandes images restent nettes** — Une image importée comme « Pointe » était réduite à 256 pixels sur son plus grand côté, et paraissait floue avec un grand pinceau. Elle n'est plus réduite jusqu'à 1024 pixels. Les images et les pinceaux déjà importés deviennent nets quand vous les importez de nouveau.
- **La texture des pinceaux importés est tracée à sa taille d'origine** — L'image de texture d'un pinceau importé de CLIP STUDIO PAINT ou de Photoshop était réduite à 256 pixels : son motif était trop petit, et une image non carrée laissait des bandes vides. Elle garde maintenant sa taille d'origine, sans bandes. Importez une nouvelle fois les pinceaux déjà importés.
- **Les pinceaux CLIP STUDIO PAINT importés sont plus proches de leur trait d'origine** — L'espacement des pinceaux réglés sur large, normal ou étroit était différent, les pinceaux à pulvérisation traçaient une grande forme au lieu de petits points, et une pointe inclinée penchait de l'autre côté. L'espacement, la pulvérisation, l'angle, la densité, la texture du papier et le début et la fin du trait sont maintenant lus comme dans CLIP STUDIO PAINT. Les pinceaux déjà importés restent tels quels. Pour les utiliser avec la nouvelle lecture, importez-les une nouvelle fois.
- **Enregistrer de très grands dessins demande bien moins de mémoire** — Avec un très grand dessin, par exemple rempli au-delà des bords du papier, l'enregistrement prenait en plus plusieurs fois la taille du dessin en mémoire. Sur une tablette qui en a peu, l'application pouvait se fermer à ce moment-là. L'ouverture d'un tel projet demande aussi un peu moins de mémoire.
- **À la fermeture, trois boutons : « Enregistrer », « Ne pas enregistrer » et « Annuler »** — « Enregistrer sous » s'y trouvait aussi, et on ne voyait pas d'emblée quel bouton fermait sans enregistrer.
- **Des PSD numérotés à la suite s'importent comme images d'un seul calque** — Des PSD groupés par numéro, comme A1, A2 et A3, s'ouvraient seulement calque par calque. Choisissez « Fusionner les calques » sous « Options » dans la fenêtre d'importation, et ils deviennent les images 1, 2 et 3 d'un même calque.
- **Laissée ouverte au repos, l'application n'empêche plus votre Mac de se mettre en veille** — Elle gardait sans cesse le périphérique audio, si bien qu'un Mac ne se mettait pas en veille tant que l'application était ouverte. Elle le libère maintenant après cinq minutes sans que vous y touchiez, et le reprend à votre retour. Elle ne le libère pas pendant la lecture d'un son.
- **L'application demande un système plus récent** — à partir de cette version, elle fonctionne sous macOS 15, iOS et iPadOS 17, Android 13 ou plus récents. Les appareils restés en dessous ne reçoivent pas la nouvelle version, mais l'application déjà installée y fonctionne toujours.

## Corrections

- Un dessin déplacé ou copié pendant un enregistrement n'est plus perdu. Si le fichier entier était en train d'être réécrit, le dessin pouvait être perdu et plus aucun enregistrement n'aboutissait.
- Un trait tracé juste après être passé à une autre image ou à un autre plan n'est plus oublié à l'enregistrement. Si vous enregistriez avant que l'écran ait suivi, le trait pouvait manquer dans le fichier, sans aucun avertissement.
- Dessiner rapidement juste après être passé à une autre image n'interrompt plus le trait.
- Un trait commencé à l'instant où vous passez à l'image suivante ne disparaît plus. Il est tracé sur la nouvelle image dès son premier point.
- Juste après un changement d'image, un trait, une annulation et un autre trait enchaînés rapidement s'exécutent dans l'ordre. L'annulation pouvait se perdre, et le premier trait restait. Un trait tracé pendant qu'une annulation vous menait à une autre image pouvait aussi disparaître. Il reste désormais, sur l'image d'arrivée.
- Dans un plan lourd, si vous lancez la lecture à l'instant où vous passez à l'image suivante, elle part de cette nouvelle image. Elle partait parfois de l'image précédente.
- Sur la ligne d'un calque, la case de feuille d'exposition et le bouton de repli répondent maintenant jusqu'à leurs bords haut et bas. Avant, appuyer près du bord sélectionnait la ligne.
- Sur un téléphone tenu à la verticale, vous pouvez maintenant fermer un projet quand plusieurs sont ouverts. Chaque ligne de la liste des projets a son bouton de fermeture.
- L'écran ne saccade plus quand vous importez un PSD fusionné. Un PSD dont des dessins sont cachés par un masque donne aussi un fichier de projet plus petit qu'avant.
- L'écran ne se fige plus un instant quand vous importez calque par calque un PSD qui en contient beaucoup.
- Quand le fichier d'un projet a disparu et que l'enregistrement échoue à la fermeture, la fenêtre reste ouverte. Elle se fermait alors que rien n'avait été enregistré.
- Sur Mac, un clic sur le bouton rouge de fermeture demande maintenant d'abord s'il faut enregistrer le travail qui ne l'est pas. Avant, la fenêtre disparaissait sans rien demander, et l'application restait dans le Dock, où un clic sur son icône ne ramenait pas la fenêtre.
- Sur Mac, la première fenêtre s'ouvre maintenant plus grande, et ⌘M (réduire) et ⌃⌘F (plein écran) fonctionnent. Elle était trop petite pour les réglages de la fenêtre d'export.
- Fermer l'application ou l'onglet d'un projet au milieu d'un trait, ou avec un texte pas encore validé, demande maintenant d'abord s'il faut enregistrer. Avant, si rien d'autre n'était à enregistrer, tout se fermait sans rien demander, et ce trait ou ce texte pouvait être perdu.
- L'écran ne se fige plus avec un projet placé dans un dossier synchronisé. Il pouvait se figer deux à cinq secondes quand vous dessiniez ou feuilletiez les images, au début d'un enregistrement ou un peu après, pendant que l'application de synchronisation lisait le fichier du projet.
- Changer un réglage, un pinceau ou un panneau n'attend plus le disque. Avec un disque lent, l'écran pouvait se figer un instant.
- Quand vient le moment de la sauvegarde auto dans un projet jamais enregistré, « Jamais enregistré » s'affiche au bas du canevas au lieu d'une fenêtre. Touchez-le pour choisir où enregistrer. La fenêtre s'ouvrait pendant que vous dessiniez, et le trait suivant ne se traçait pas.
- Un dessin copié d'un autre projet et collé reste tel quel après la fermeture de ce projet. Une fois celui-ci fermé et beaucoup d'autres dessins affichés, le dessin collé pouvait paraître vide ou ne pas s'enregistrer.
- Des dessins de tailles différentes importés avec une feuille de temps vont tous dans leurs cellulos. Seuls ceux de la première taille y allaient ; les autres restaient sur des lignes à part.
- Quand un fichier disparu est de retour, « Actualiser depuis le fichier » le retire des fichiers multimédias introuvables. Il y restait jusqu'à la réouverture du projet.
- Sous Windows, les raccourcis fonctionnent toujours quand vous changez la langue du clavier. Un raccourci défini sur une touche qui varie selon la langue, comme « = » et « ^ », pouvait ne plus répondre après le changement.
- Sur les ordinateurs Windows dotés d'une carte graphique NVIDIA, l'application ne se ferme plus juste après son démarrage. Cela pouvait arriver, rarement.
- Sous Windows, quand le périphérique graphique s'arrête et que vous appuyez sur « Enregistrer et redémarrer », l'application relancée s'affiche au premier plan. Elle restait cachée derrière les autres fenêtres, comme si elle s'était fermée.
- Sous Windows, la fenêtre de l'application s'affiche au premier plan au démarrage. Quand l'écran de démarrage disparaissait, elle passait derrière d'autres fenêtres, comme l'Explorateur de fichiers.
- Sous Windows, l'application ne se fige plus quand la fenêtre de choix de fichier tarde à s'ouvrir. Avec un dossier réseau lent à répondre, toute l'application pouvait rester bloquée plusieurs dizaines de secondes. Elle ne se fige plus non plus quand vous ouvrez ou déposez un fichier d'un dossier réseau injoignable, ni pendant la recherche de médias manquants.
- Sous Windows, un trait tracé pendant que l'application se fige un instant garde sa forme. Il pouvait ressortir redressé ou emmêlé.
- Un projet dont un plug-in d'effet ne termine jamais son calcul s'ouvre sans long blocage. L'application se figeait environ une seconde pour chaque image portant cet effet.
- Quand vous utilisez « Convertir en plan lié » sur des plans faits séparément, les clés de transformation, de caméra et d'effet de même nom prennent la même valeur. Chaque plan gardait la sienne, et modifier l'une changeait soudain l'autre.
- Sur iPhone et iPad, un trait tracé au doigt commence de façon plus ronde, avec moins d'angle. La ligne droite par laquelle il pouvait commencer est réduite.
- Avec « Anticrénelage » activé, « Remplissage » donne maintenant une couleur pleine jusqu'au bord du canevas. La dernière rangée de pixels restait légèrement transparente.
- Quand vous exportez ou importez un film très long, les nombres d'« Entrée » et de « Sortie » tiennent sur une ligne. Ils se coupaient sur deux lignes.
- Quand vous supprimez tous les plans qui ont un conte, un nouveau conte commence avec son nom par défaut et visible. Il reprenait le nom du conte supprimé, et restait masqué si celui-ci l'était.
- Sur un appareil Android dont la première langue est le chinois traditionnel et qui a une deuxième langue, l'application démarre en chinois traditionnel. Elle démarrait dans la deuxième langue.
- Dans la fenêtre d'importation, vous pouvez faire glisser la limite entre la liste et l'image pour changer la largeur de la liste. Cette limite ne pouvait pas être saisie.
- Quand vous faites glisser l'onglet d'un panneau vers la partie vide de la rangée d'onglets, le repère montre l'endroit où il se posera : au bout. Il s'affichait au début, alors que l'onglet se posait au bout.
- Avec un téléphone tenu à la verticale et la « Taille de l'interface » à 100 %, tous les onglets des Préférences sont visibles. Le dernier dépassait le bord droit de la fenêtre et ne pouvait pas être ouvert au doigt. Le résultat d'un export, dont on ne voyait qu'une lettre, se lit maintenant en entier.
- La fenêtre d'informations, les licences, le menu du clic droit d'un champ de texte et « Préférences » › « Système » s'affichent maintenant dans la langue choisie. Des mots y restaient en anglais.
- Le premier écran ne tarde plus quand vous rouvrez l'application après une fermeture inattendue, ou après l'avoir balayée pour la fermer sur un téléphone ou une tablette. Les fichiers temporaires de la fois précédente sont maintenant supprimés à part.
- Avec un téléphone tenu à la verticale, l'aperçu se place en haut dans la fenêtre d'importation et dans « Ajuster le papier », et la liste et les réglages occupent toute la largeur en dessous. Placés à côté de l'aperçu, ils étaient trop étroits.
- Dans une fenêtre étroite, tous les boutons de zoom et de rotation au-dessus du canevas restent accessibles. Leurs extrémités passaient sous les panneaux ouverts de chaque côté.
- Quand vous copiez la ligne de la caméra avec d'autres lignes et collez depuis la ligne de transition du panneau Conte, les clés de caméra vont maintenant au bon endroit du plan. À partir du deuxième plan, elles se retrouvaient après la fin du plan.
- Avec un téléphone ou une tablette à la verticale, la fenêtre d'export place l'aperçu en haut et les réglages en dessous, visibles ensemble. Sur un téléphone, seule la gauche de l'aperçu s'affichait, et il fallait faire défiler vers le côté pour voir les réglages.
- Quand l'appareil est très occupé, l'application n'annonce plus que le périphérique graphique s'est arrêté et ne demande plus de redémarrer. Elle prenait une réponse lente pour un arrêt.
- Quand un écran étroit fait apparaître une barre de défilement sur la ligne de boutons de la timeline ou du panneau Conte, les boutons répondent sur toute leur hauteur. La barre en couvrait le bas, et celle de droite déplaçait la ligne dans le mauvais sens.
- La fenêtre d'export s'ouvre toujours sur la plage entière et le nom du plan ou du projet. La plage réduite avec « Entrée » et « Sortie » et le nom de fichier saisi restaient pour l'export suivant, même dans un autre projet.
- Sur Android, la durée et la cadence d'une vidéo sont lues correctement. Une vidéo pouvait finir par une image vide de trop, et une cadence de 23,976 ou 29,97 i/s être lue comme 24 ou 30.
- Sur Android, ouvrir un fichier illisible parce que l'autorisation « Tous les fichiers » est désactivée indique maintenant tout de suite pourquoi, avec un bouton vers les réglages. « Téléchargement depuis le cloud » continuait sans fin.
- Une vidéo dont les images ne sont pas espacées régulièrement, comme un enregistrement d'écran, est maintenant importée en entier. Des images manquaient, ou la fin était coupée.
- Quand le son d'une vidéo commence après ses images, il s'entend maintenant au bon moment. Il s'entendait d'autant trop tôt.
- Les sons longs s'entendent toujours après un enregistrement. Très rarement, un son pouvait devenir muet à la lecture et dans les vidéos exportées après un enregistrement, jusqu'à la réouverture du projet. Si un son ne peut pas être lu, l'application vous le signale maintenant.
- Un export va jusqu'au bout même si une image n'a pas pu être dessinée. Il s'arrêtait là dès que la carte graphique échouait sur une seule image. Vous choisissez maintenant de la redessiner ou de continuer sans elle, et les plans et images laissés de côté sont indiqués à la fin.
- « File d'attente » et « Préréglages », dans la fenêtre d'export, s'ouvrent maintenant quand on appuie dessus, même sur l'écran plus petit d'un portable ou d'une tablette. Repliés faute de place, ils restaient fermés.
- Quand vous supprimez un plan, ou que vous annulez sa duplication, ses images quittent aussi la mémoire. Les images des plans disparus y restaient, et la mémoire utilisée augmentait.
- Quand vous revenez à un plan après en avoir créé, dupliqué ou supprimé un, vous retrouvez le calque sur lequel vous travailliez, même si vous y revenez en annulant. Vous étiez déplacé sur le calque du haut.
- Un « Flou gaussien » exporté avec le script AE s'étale maintenant dans After Effects avec presque les mêmes couleurs que dans l'application. Là où deux couleurs se touchent, elles se mélangeaient autrement. Il arrive dans After Effects sous le nom « Flou encadré accéléré ».
- Dans la fenêtre d'importation, appuyez sur le bouton d'activation d'une ligne et faites glisser vite vers le haut ou le bas : toutes les lignes traversées basculent maintenant, même si la liste est longue. La liste défilait, et seule la première ligne basculait.
- La fenêtre d'importation ne se fige plus quand vous y ajoutez de nombreuses images d'un dossier partagé. Avec 1 500 images, elle se figeait environ une seconde. Les saccades avec une très longue suite d'images numérotées sont corrigées aussi.
- Quand la caméra est plus large que le canevas, une « Image » exportée avec « Vue caméra » activée garde maintenant, autour du canevas, le fond que vous avez choisi. Cette marge était recouverte d'un noir semi-transparent.
- L'exportation d'une image contenant un dessin illisible s'arrête maintenant toujours pour vous demander quoi faire. Il arrivait, rarement, que ce dessin soit omis sans vous le demander.
- « Ajuster la timeline à la vue » revient toujours à la première image du plan. Selon la taille de la fenêtre et la position du défilement, seul le zoom changeait et le début du plan restait hors de l'écran.
- Dans le conte, les images des cases suivantes restent visibles pendant que vous faites glisser la fin d'une case. Elles paraissaient vides jusqu'au relâchement.
- Dans la timeline, le petit bouton qui choisit de maintenir ou de répéter après la fin des images ouvre maintenant son menu quand vous relâchez dessus. Il s'ouvrait dès l'appui : un simple frôlement du stylet, ou un glissement commencé là, faisait apparaître le menu.
- Importer un fichier de pinceau mal formé ne crée plus de fichier hors du dossier de pinceaux de l'application. Supprimer un tel pinceau pouvait aussi supprimer un fichier hors de ce dossier : c'est corrigé.
- Un trait dessiné sur un calque avec « Flou objectif appareil photo » ou un plug-in FX s'affiche maintenant en entier. Pendant le dessin, une partie carrée paraissait parfois vide. Les images enregistrées n'étaient pas touchées.
- Garder un raccourci enfoncé n'active ou ne désactive plus qu'une seule fois. L'option changeait sans cesse tant que la touche était enfoncée, et encore un peu après.
- Si un export par-dessus un fichier existant échoue, le fichier d'origine reste tel quel. Le fichier à remplacer pouvait être supprimé lui aussi.
