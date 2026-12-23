## Nouveautés de cette version

## Nouveau

- **Lueur diffuse** — Fait briller les parties claires d'une image et les laisse rayonner autour d'elles. Ajoutez « Lueur diffuse » depuis le menu « Effets » › « Vidéo » › « Esthétiques ». Réglez à partir de quelle clarté elle apparaît (« Seuil »), jusqu'où elle s'étend (« Rayon ») et sa force (« Intensité »), ou teintez-la de deux couleurs avec « A et B ». Elle est faite pour correspondre à la Lueur diffuse d'After Effects et se transmet telle quelle à l'export avec le script AE.
- **Les dossiers arrivent en groupes** — Chaque dossier ouvert forme un groupe dans la fenêtre d'importation, et ses dessins, sons et feuilles de temps vont dans le plan dont le numéro figure dans le nom du dossier. Si ce plan n'existe pas, il est créé. Pour chaque groupe, vous pouvez corriger le numéro du plan ou choisir plutôt un dossier du plan actuel, un nouveau projet ou les médias. Vous pouvez aussi créer un « Groupe vide » et y faire glisser des lignes. Sous Windows, macOS et Linux, plusieurs dossiers s'ouvrent à la fois.
- **Les mouvements de caméra s'écrivent sur le canevas** — Le long du trajet de la caméra, vous lisez de quelle clé à quelle clé elle va, et comment : par exemple « A→B PAN ». Des mouvements du même type qui se suivent s'écrivent une seule fois, « A→C PAN ». Une pointe de flèche marque chaque endroit où le trajet atteint une clé et montre dans quel sens il va. Les images exportées avec le travail de caméra portent les mêmes indications.
- **« Incrustation » affiche le nom du plan et le temps par-dessus l'image** — Dépliez la ligne « Cut » du panneau Conte : « Incrustation » est tout en bas. Activez son fx et trois lignes apparaissent en haut à droite de l'image : le nom du plan avec le numéro de la case du conte, le temps dans le plan et le temps dans tout le film. Elles figurent aussi dans la lecture et dans l'export vidéo. Sur le canevas, vous pouvez faire glisser le tout, changer la taille, « Couleur du texte » et « Couleur de la boîte », et poser des clés.

## Améliorations

- **Les flous sont plus rapides** — Sur une image qui n'occupe qu'une partie du cadre, « Flou gaussien » et « Flou directionnel » s'affichent environ deux à trois fois plus vite. « Flou directionnel » est tout aussi accéléré sur une image qui remplit le cadre.
- **Les images numérotées s'importent plus vite** — Avant, chaque fichier était lu deux fois. Il n'est plus lu qu'une fois, et les TGA se décodent plus vite (Surface Pro 11, 83 fichiers TGA de 15 Mo chacun : 7 s → 2 s). Les PNG arrivent aussi environ 1,2 à 1,8 fois plus vite.
- **Les dessins absents de la feuille sont signalés** — À l'importation d'une feuille de temps, un dessin sans cellulo sur la feuille n'est placé sur aucune image. Avant, rien ne le disait. Maintenant, l'application indique combien il y en a et dans quel calque. Les dessins restent dans leurs calques.
- **Les nombres d'une fenêtre se modifient dans leur case** — Avant, appuyer sur une case ouvrait le pavé numérique. Maintenant, vous y tapez, sélectionnez en faisant glisser et effacez comme dans n'importe quel champ de texte. Le crayon à droite de la case ouvre le pavé. Les tailles du canevas et de la caméra, un nouveau plan, la fréquence d'images, le « Décalage » d'un son et les autres cases fonctionnent toutes ainsi.
- **Ce qui n'a pas trouvé de place au collage est signalé** — Si vous copiez plusieurs lignes et les collez trop bas, ou si vous collez des clés d'une ligne que ce plan n'a pas, ce qui n'a pas de place est laissé de côté. Avant, rien ne le disait. Maintenant, l'application indique combien d'éléments n'ont pas été collés.
- **« Convertir en plan lié » montre tout ce qui change** — Avant, seuls les dessins et les effets remplacés étaient listés. Maintenant, les réglages de calque, comme le mode de fusion et l'opacité, et les clés figurent aussi dans la fenêtre, avant la conversion.

## Corrections

- Des dessins de tailles différentes importés avec une feuille de temps vont tous dans leurs cellulos. Seuls ceux de la première taille y allaient ; les autres restaient sur des lignes à part.
- Sous Windows, quand le périphérique graphique s'arrête et que vous appuyez sur « Enregistrer et redémarrer », l'application relancée s'affiche au premier plan. Elle restait cachée derrière les autres fenêtres, comme si elle s'était fermée.
- Un projet dont un plug-in d'effet ne termine jamais son calcul s'ouvre sans long blocage. L'application se figeait environ une seconde pour chaque image portant cet effet.
- Quand vous utilisez « Convertir en plan lié » sur des plans faits séparément, les clés de transformation, de caméra et d'effet de même nom prennent la même valeur. Chaque plan gardait la sienne, et modifier l'une changeait soudain l'autre.
- Quand l'affichage est lent, les appuis rapides sur + et − d'une barre et sur les boutons de page comptent tous. Certains se perdaient.
- Sur iPhone et iPad, une courbe tracée vite au doigt est ronde dès son début. Elle commençait par une ligne droite.
- Sur un appareil Android dont la première langue est le chinois traditionnel et qui a une deuxième langue, l'application démarre en chinois traditionnel. Elle démarrait dans la deuxième langue.
