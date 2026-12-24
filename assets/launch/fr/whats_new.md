## Nouveautés de cette version

## Nouveau

- **Lueur diffuse** — Fait briller les parties claires d'une image et les laisse rayonner autour d'elles. Ajoutez « Lueur diffuse » depuis le menu « Effets » › « Vidéo » › « Esthétiques ». Réglez à partir de quelle clarté elle apparaît (« Seuil »), jusqu'où elle s'étend (« Rayon ») et sa force (« Intensité »), ou teintez-la de deux couleurs avec « A et B ». Elle est faite pour correspondre à la Lueur diffuse d'After Effects et se transmet telle quelle à l'export avec le script AE.
- **Les dossiers arrivent en groupes** — Chaque dossier ouvert forme un groupe dans la fenêtre d'importation, et ses dessins, sons et feuilles de temps vont dans le plan dont le numéro figure dans le nom du dossier. Si ce plan n'existe pas, il est créé. Pour chaque groupe, vous pouvez corriger le numéro du plan ou choisir plutôt un dossier du plan actuel, un nouveau projet ou les médias. Vous pouvez aussi créer un « Groupe vide » et y faire glisser des lignes. Sous Windows, macOS et Linux, plusieurs dossiers s'ouvrent à la fois.

## Améliorations

- **Les flous sont plus rapides** — Sur une image qui n'occupe qu'une partie du cadre, « Flou gaussien » et « Flou directionnel » s'affichent environ deux à trois fois plus vite. « Flou directionnel » est tout aussi accéléré sur une image qui remplit le cadre.
- **Les images numérotées s'importent plus vite** — Avant, chaque fichier était lu deux fois. Il n'est plus lu qu'une fois, et les TGA se décodent plus vite (Surface Pro 11, 83 fichiers TGA de 15 Mo chacun : 7 s → 2 s). Les PNG arrivent aussi environ 1,2 à 1,8 fois plus vite.
- **Les dessins absents de la feuille sont signalés** — À l'importation d'une feuille de temps, un dessin sans cellulo sur la feuille n'est placé sur aucune image. Avant, rien ne le disait. Maintenant, l'application indique combien il y en a et dans quel calque. Les dessins restent dans leurs calques.

## Corrections

- Des dessins de tailles différentes importés avec une feuille de temps vont tous dans leurs cellulos. Seuls ceux de la première taille y allaient ; les autres restaient sur des lignes à part.
- Sous Windows, quand le périphérique graphique s'arrête et que vous appuyez sur « Enregistrer et redémarrer », l'application relancée s'affiche au premier plan. Elle restait cachée derrière les autres fenêtres, comme si elle s'était fermée.
- Un projet dont un plug-in d'effet ne termine jamais son calcul s'ouvre sans long blocage. L'application se figeait environ une seconde pour chaque image portant cet effet.
