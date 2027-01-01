# File format · Format des fichiers

A Filiation tree is a GEDCOM file, version 5.5.1 or 7. Everything the standard can say is written the standard way. The tags below, which start with an underscore, hold the rest. Other programs keep them or ignore them.

> Un arbre Filiation est un fichier GEDCOM, version 5.5.1 ou 7. Tout ce que la norme sait dire est écrit selon la norme. Les balises ci-dessous, qui commencent par un tiret bas, portent le reste. Les autres logiciels les gardent ou les ignorent.

## Format number · Numéro de format

The header holds `1 _FILI 1`. The number is written the first time the tree is changed; opening a file writes nothing. A file without a number comes from another program, or from Filiation before 1.0.

> L'en-tête contient `1 _FILI 1`. Le numéro s'écrit à la première modification de l'arbre ; ouvrir un fichier n'écrit rien. Un fichier sans numéro vient d'un autre logiciel, ou de Filiation avant la 1.0.

Filiation opens a file with a higher number for reading only, and never writes to it. “Save a copy” then copies it byte for byte. The number goes up only when an older version could lose or distort something by rewriting the file. A new tag that older versions keep untouched does not change it.

> Filiation ouvre en lecture seule un fichier dont le numéro est plus élevé, et n'y écrit jamais. « Enregistrer une copie » le copie alors à l'octet près. Le numéro n'augmente que si une ancienne version risque de perdre ou de fausser quelque chose en réécrivant le fichier. Une nouvelle balise que les anciennes versions gardent telle quelle ne le change pas.

Versions before 1.0 do not know this number and do not check it.

> Les versions antérieures à la 1.0 ne connaissent pas ce numéro et ne le vérifient pas.

## Unknown tags · Balises inconnues

A tag Filiation does not know stays where it is, with its value and everything under it, and is written back on save.

> Une balise que Filiation ne connaît pas reste à sa place, avec sa valeur et tout ce qu'elle contient, et repart à l'enregistrement.

## Tags · Balises

“Since” is the first version that wrote or read the tag.

> « Depuis » est la première version qui a écrit ou lu la balise.

| Tag · Balise | Under · Sous | Meaning · Sens | Values · Valeurs | Since · Depuis |
| --- | --- | --- | --- | --- |
| `_FILI` | `HEAD` | Format number · Numéro de format | `1` | 1.0.0 |
| `REFN` + `TYPE Filiation` | `INDI` | Readable reference · Référence lisible | `ID_LAV_012` | 0.9.7 |
| `_ASSO` | event, `INDI`, `FAM` · fait, `INDI`, `FAM` | Witness or godparent without a record of their own (5.5.1) · Témoin ou parrain sans fiche (5.5.1) | name, role in `RELA` · nom, rôle dans `RELA` | 0.6.0 |
| `_WITN`, `_GODP` | event · fait | Witness, godparent from other programs; read, never created · Témoin, parrain d'autres logiciels ; lus, jamais créés | name or link · nom ou lien | 0.6.0 |
| `_FREL`, `_MREL` | `FAM` › `CHIL` | Link with the first and second parent, when they differ · Lien avec le premier et le second parent, s'ils diffèrent | `Natural`, `Adopted`, `Foster`, `Step` | 0.6.0 |
| `_TODO` | `INDI`, `FAM` | Research journal entry · Recherche du journal | question; `STAT` (`OPEN`, `ASKED`, `FOUND`, `NOTHING`), `DATE`, `TITL`, `REPO` › `CALN`, `NOTE` | 0.7.0 |
| `_ID` | `_TODO` | Stable identifier, cited by readings · Identifiant stable, cité par les lectures | text · texte | 0.11.0 |
| `_EVEN` | `_TODO` | Record being looked for · Acte cherché | `BIRT`, `MARR`, `DEAT` | 0.11.0 |
| `_PORTRAIT` | `OBJE` | Picture chosen, or refused, as a portrait · Image retenue, ou écartée, comme portrait | `Y`, `N` | 0.10.0 |
| `_LINE` | record · enregistrement | Line sheet; `TITL`, `NOTE`, `OBJE`, `SOUR` · Fiche de lignée | | 0.10.0 |
| `_HEAD` | `_LINE` | Ancestor the sheet belongs to · Ancêtre auquel la fiche est attachée | link · lien `@I1@` | 0.10.0 |
| `_ORIG`, `_JOBS`, `_ARMS` | `_LINE` | Origin, trades, coat of arms · Origine, métiers, blason | text · texte | 0.10.0 |
| `_PROOF` | `INDI` › `FAMC` | Evidence for the link with one parent; `PAGE`, `QUAY`, `TEXT`, `NOTE`, `DATE` · Preuve du lien avec un parent | link to the source, or text · lien vers la source, ou texte | 0.11.0 |
| `_PARE` | `_PROOF` | Parent concerned · Parent visé | link · lien `@I5@` | 0.11.0 |
| `_ROLE` | `_PROOF` | What the record says of the link · Ce que l'acte dit du lien | `PROVES`, `SUPPORTS`, `CONTRADICTS`, `SILENT` | 0.11.0 |
| `_ASIDE` | `_PROOF` | Why a contradiction was set aside · Pourquoi une contradiction est écartée | text · texte | 0.11.0 |
| `_KNOWN` | `_PROOF` | Known in the family, without a record · Connu de la famille, sans acte | `Y` | 0.11.0 |
| `_BY` | `_PROOF`, `_READ` | Who declared or read it · Qui l'a déclaré ou lu | name · nom | 0.11.0 |
| `_REGI` | `SOUR` (record · fiche) | This source is a register; period in `DATE`, viewer address in `WWW` · Cette source est un registre ; période dans `DATE`, visionneuse dans `WWW` | | 0.11.0 |
| `_COMM` | `_REGI` | Town covered, one line each · Commune couverte, une ligne chacune | text · texte | 0.11.0 |
| `_ACTS` | `_REGI` | Kinds of records · Types d'actes | `BIRT`, `BAPM`, `MARR`, `DEAT`, `BURI`, `TABL`, separated by commas · séparés par des virgules | 0.11.0 |
| `_IMGS` | `_REGI` | Number of images · Nombre d'images | number · nombre | 0.11.0 |
| `_MARK` | `_REGI` | Date seen on an image, in `DATE` · Date vue sur une image, dans `DATE` | image number · numéro d'image | 0.11.0 |
| `_READ` | `_REGI` | Images read; `TYPE` (`FULL`, `TARGET`), `_TODO` for each search, `DATE`, `NOTE` · Images lues | `12` or `12-40` | 0.11.0 |
| `_FLAW` | `_REGI` | Image that cannot be used; `TYPE` (`MISSING`, `ILLEGIBLE`) · Image inutilisable | image number · numéro d'image | 0.11.0 |
| `_LATE` | `_REGI` | Record to enter later, described in `NOTE` · Acte à saisir plus tard, décrit dans `NOTE` | image number · numéro d'image | 0.11.0 |

## What is not in the file · Ce qui n'est pas dans le fichier

Accepted anomalies, saved filters, favourites, media folders, the historical context list and the sharing settings belong to the computer. They are not in the GEDCOM file and do not follow it to another computer.

> Les anomalies acceptées, les filtres enregistrés, les favoris, les dossiers de médias, la liste du contexte historique et les réglages du partage appartiennent à l'ordinateur. Ils ne sont pas dans le fichier GEDCOM et ne le suivent pas sur un autre ordinateur.
