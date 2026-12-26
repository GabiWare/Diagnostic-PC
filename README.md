# Diagnostic PC

Un logiciel gratuit qui vérifie la santé d'un PC Windows, explique ce qui ne va pas avec des mots simples et propose les corrections. **Rien n'est modifié sans votre accord.**

![Page d'accueil](captures/accueil.png)

## Ce qu'il fait

- **Diagnostic complet en 5 étapes :** virus, état du PC, Internet et mises à jour, fichiers inutiles, puis un plan d'action où vous cochez ce que vous voulez faire. À la fin, une note sur 100 et un rapport : ce qui est à traiter vient en premier, avec un bouton qui ouvre directement le bon réglage, le bon fichier ou le bon site.
- **Mises à jour :** logiciels, Windows et pilotes, classés par importance. Un bouton ouvre la page officielle pour le BIOS, la carte mère, la carte graphique et les périphériques, avec la version installée à comparer.
- **Applications :** désinstallation propre et gestion des tâches planifiées.
- **Doublons :** fichiers en double, gros fichiers oubliés, restes de logiciels. Un petit logo à côté de chaque nom ouvre directement le fichier ou le dossier. Vous choisissez : Corbeille ou suppression définitive.
- **Fiche du PC :** tout le matériel sur une page, à exporter ou à ouvrir sur le téléphone.
- **Comptes :** les sessions du PC.
- **Démarrage :** les programmes lancés avec Windows, avec un interrupteur pour chacun.
- **Disques :** optimisation (TRIM ou défragmentation), recherche d'erreurs, réparation du disque et des fichiers de Windows.
- **Surveillance des clés USB :** dès qu'une clé est branchée, elle est vérifiée et une fenêtre montre chaque étape, puis le résultat avec le détail de chaque anomalie, même si le logiciel est fermé. Aucun programme ne reste ouvert entre deux branchements. Proposée à la première ouverture, réglable ensuite.
- **Clé USB :** analyse de tous les fichiers, visibles ou cachés, puis formatage en NTFS, exFAT, FAT32 ou FAT.
- **Paramètres :** étapes du diagnostic, éléments à ignorer, mode nuit, jour ou automatique, rappel régulier, menu contextuel (clic droit) de Windows avec les commandes de votre choix.
- **Mise à jour du logiciel :** à chaque ouverture, il regarde si une nouvelle version est sortie et l'installe si vous acceptez, après avoir contrôlé chaque fichier. Une page « Nouveautés » montre ensuite ce qui a changé.

| | |
|---|---|
| ![Résultats](captures/resultats.png) | ![Diagnostic](captures/diagnostic.png) |
| ![Doublons](captures/doublons.png) | ![Mode jour](captures/mode-jour.png) |

![Une clé vérifiée dès le branchement](captures/surveillance.png)

## Ce qu'il faut

- Windows 10 ou 11
- Les droits administrateur
- Rien à installer : PowerShell 5.1 est déjà dans Windows

> [!NOTE]
> Le logiciel a été testé sur deux PC seulement. Si vous l'essayez sur un portable ou sous Windows 10, votre retour est précieux.

## Le lancer

1. Téléchargez **`Diagnostic-PC.zip`** depuis la [dernière version](https://github.com/GabiWare/Diagnostic-PC/releases/latest).
2. **Extrayez tout le ZIP** dans un dossier. Le logiciel ne fonctionne pas depuis l'intérieur du ZIP.
3. Double-cliquez sur **`Diagnostic PC.bat`**, puis répondez **Oui** à Windows. Pour les fois suivantes, **Paramètres → Démarrage** peut créer un raccourci sur le Bureau, sans fenêtre noire.

Si Windows affiche « Windows a protégé votre ordinateur », c'est parce que le fichier vient d'Internet et n'est pas signé. Le code est lisible en entier : vous pouvez le vérifier avant de cliquer sur « Informations complémentaires », puis « Exécuter quand même ».

Le mode d'emploi complet est dans [`LISEZ-MOI.txt`](Diagnostic%20PC/LISEZ-MOI.txt).

## Vos données

Les rapports restent sur votre PC, dans `Diagnostic PC\Rapports`. Ils contiennent le nom du PC, son matériel et ses logiciels : **regardez-les avant de les partager.**

Le logiciel n'envoie aucun rapport et n'a pas de statistiques d'utilisation. Il se connecte à Internet seulement pour :

| Quoi | Où |
|---|---|
| Vérifier la connexion | Microsoft, puis Cloudflare si besoin |
| Mesurer le débit (sauf sur une connexion limitée) | OVHcloud, Cloudflare, Tele2 |
| Chercher et installer les mises à jour | Windows Update, winget |
| Chercher une nouvelle version du logiciel, à chaque ouverture (désactivable) | GitHub |
| Deuxième avis antivirus, si vous le demandez | Microsoft Safety Scanner |
| Chercher un pilote, un BIOS ou une mise à jour, si vous le demandez | Catalogue Microsoft, site du fabricant ou de l'éditeur, Bing (avec le modèle du matériel ou le nom du logiciel) |

Le partage par QR code passe par votre réseau local, pendant une durée limitée. Le QR code « Pas sur le même Wi-Fi ? » contient directement le résumé, sans réseau.

## À savoir avant de l'utiliser

Ce logiciel peut désinstaller des programmes, supprimer des fichiers et formater une clé USB **quand vous le demandez**. Il est fourni tel quel, sans garantie : sauvegardez vos fichiers importants avant. Il ne remplace pas un antivirus.

La surveillance des clés USB a ses limites : Windows rend une clé accessible dès le branchement, donc attendez le résultat avant de l'ouvrir. Une fausse clé qui se fait passer seulement pour un clavier n'est pas détectée. **Coupez la surveillance dans les Paramètres avant de supprimer le logiciel**, pour remettre les réglages de Windows comme avant.

## Vérifier que rien n'a été modifié

`Diagnostic PC\outils\sceau.json` contient l'empreinte SHA-256 de chaque fichier. L'empreinte de cette version est affichée dans **Paramètres → À propos**, où le bouton « Vérifier les fichiers » les contrôle.

Empreinte de la version v6.01 : **C6A2-A092**

## Droits

© 2026 GabiWare. Tous droits réservés.
