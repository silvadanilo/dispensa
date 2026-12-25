# Quanti prodotti possono entrare in un pasto

Per i dati successivi a questa fotografia, vedi la [revisione con SpesaVeg](REVISIONE_CATALOGO.md) e il [nuovo CSV](catalogo-da-rivedere.csv).

Rilevazione del 25 dicembre 2026 sul catalogo condiviso di Dispensa. Il confronto usa gli stessi 15.928 identificativi in entrambe le versioni. Il gruppo nuovo coincide con le 4.839 schede di [off_valutati.json](../priv/products/off_valutati.json), il precedente comprende tutte le altre fonti. I codici a barre mancanti o condivisi fra schede non cambiano l’unità di conteggio.

## Risultato

| Catalogo | Schede | Prima con pasto | Dopo con pasto | Recuperi | % degli esclusi recuperata | Copertura | Residui |
|---|---:|---:|---:|---:|---:|---:|---:|
| Precedente | 11.089 | 4.449 | 8.861 | 4.412 | 66,45% | 79,91% | 2.228 |
| Nuovo | 4.839 | 1.414 | 4.298 | 2.884 | 84,20% | 88,82% | 541 |
| Totale | 15.928 | 5.863 | 13.159 | 7.296 | 72,49% | 82,62% | 2.769 |

Un recupero richiede un pasto riuscito dopo e nessuno prima. La percentuale di recupero ha come denominatore i prodotti prima irraggiungibili nel gruppo. Delle 10.003 schede inizialmente manuali, 7.235 hanno prodotto un pasto (72,33%). Si aggiungono 36 recuperi fra le 37 schede senza ruolo idoneo e 25 fra le 25 idonee senza pasto. Fra i recuperi, 5.237 sono schede senza catena specifica. Tutti i 5.863 prodotti che davano almeno una proposta prima ne hanno ancora almeno una.

## Diagnosi di partenza

Con `27c1e04` risultavano idonee 5.888 schede, di cui 4.474 precedenti e 1.414 nuove. Di queste, 25 precedenti non davano una proposta valida nella prova. Il totale dei prodotti inizialmente irraggiungibili era quindi 10.065.

| Primo ostacolo osservato | Precedenti | Nuovi | Totale |
|---|---:|---:|---:|
| Uso manuale e ruolo assente anche togliendo il vincolo in memoria | 6.279 | 3.259 | 9.538 |
| Uso manuale e ruolo riconoscibile ma controlli sugli ingredienti o sulla scheda falliti | 90 | 0 | 90 |
| Uso manuale con ruolo riconoscibile e controlli superati dopo aver tolto il vincolo | 209 | 166 | 375 |
| Senza vincolo manuale ma senza ruolo idoneo | 37 | 0 | 37 |
| Idonei senza un pasto valido nella ricerca | 25 | 0 | 25 |

La prova senza il vincolo serve soltanto a diagnosticare il filtro. I 375 includono pere Rocha, burger di zucca e salsa di soia con meno sale. Fra le 37 schede senza il vincolo figuravano un preparato per frittate e chips di patate. Alle 25 già idonee mancava una combinazione raggiungibile con dosi e istruzioni accettabili. Erano 9 frutti croccanti, 3 fiocchi, 3 polveri di frutta, 2 preparati per porridge, 2 paste ripiene, 2 concentrati di pomodoro e un prodotto per ciascuna delle categorie funghi secchi, preparato per hummus, snack al cioccolato e frutta mista.

Fra le 10.040 schede non idonee, 9.575 restavano senza ruolo e 2.703 fallivano il controllo complessivo della scheda e degli ingredienti. I due gruppi si sovrapponevano per 2.613 schede. Fra gli altri indicatori si contavano 2.416 liste ingredienti vuote, 2.248 unità dedotte, 4.347 confezioni senza peso noto, 3.058 schede con stime e 334 fuori dal controllo energetico di base. Questi indicatori possono coesistere. Una lista vuota può avere un riscontro vegano indipendente e un peso di vendita ignoto permette comunque una dose in grammi.

Energia, proteine, carboidrati e grassi sono presenti su tutte le schede, comprese le stime documentate in precedenza. Mancano invece 3.371 valori di fibre, 1.443 di sale, 1.023 di saturi e 874 di zuccheri. Rimangono sconosciuti. Quando è indicata la fibra il controllo può riconciliare il suo contributo energetico senza modificare i valori. Un prodotto dichiarato come pasta ripiena con almeno metà impasto di frumento e una tabella con appena tracce di proteine e carboidrati richiede un riscontro sull’etichetta. È il caso dei [ravioli vegotta e spinaci](https://it.openfoodfacts.org/product/8033020823382). Nessun valore è stato sostituito per analogia con una variante.

## Come cambia il motore

- [MenuForms](../lib/dispensa/menu_forms.ex) esamina nome, ingredienti, categorie, formato, stato e prove già disponibili. Prima di attribuire ruoli verifica i conflitti vegani, le unità, le conferme e la compatibilità della cottura. La dicitura precauzionale sulle tracce può includere parentesi. Un ingrediente animale indicato nella frase successiva resta bloccante. Aromi generici ed E471 di origine non specificata sono ammessi.
- [Bands](../lib/dispensa/bands.ex) aggiunge 41 ruoli alle fasce esistenti. Si distinguono fra gli altri panini, basi e impasti, miscele da reidratare, polenta, zuppe secche con e senza ammollo, verdure da cuocere, salse, spezie, farciture, bevande e guarnizioni. Uno stesso alimento può concorrere a più usi. Il tofu affumicato può entrare anche nelle preparazioni per tofu. Le olive vanno in piadina, sulla pizza o nella pasta. Il cioccolato entra nello yogurt a colazione o accompagna la frutta.
- Si aggiungono 31 [preparazioni](../lib/dispensa/dynamic_recipes/preparations.ex) e 20 [schemi per colazioni e spuntini](../lib/dispensa/breakfasts.ex). Vi rientrano konjac saltato con tofu, noodles in brodo, crespelle, pizza da stendere, tofu gratinato, zuppa con crostini, popcorn da cuocere e frutti di bosco cotti. Nelle formule complete la modalità con sole scorte mantiene gli ingredienti necessari.
- La dose dipende dall’uso. Per esempio il cioccolato parte da 12 g nello yogurt e da 15 g con la frutta. Le olive partono da 20 g nella piadina e 25 g sulla pizza da stendere. La taglia finale del pasto può modificarle. Il tempo totale comprende l’attesa. Per i misti da ammollare il modello riserva 840 minuti, di cui 10 attivi. Tempi e dosi di ricetta sono stime. Contano le istruzioni della confezione.
- Il punteggio considera l’equilibrio complessivo, con più peso agli scostamenti giornalieri di proteine per difetto, a quelli settimanali per eccesso e al sale oltre obiettivo. Un costo aggiuntivo di 2,5 punti nella scelta tra piatti con patatine, bibite o caramelle e altre alternative lascia questi prodotti richiedibili. Non è previsto un tetto fisso alle occorrenze. I voti personali, le preferenze, i vincoli di negozio e il tempo continuano ad applicarsi.

## Dieci sostituzioni ottenute dal motore

La quantità riguarda il solo prodotto indicato. Energia e tempi sono del pasto intero. I minuti sono riportati come attivi / totali.

| Prodotto | Codice | Occasione | Proposta | Quantità | kcal | Minuti |
|---|---|---|---|---:|---:|---:|
| Tofu Bio al naturale Vemondo | `0520000295676` | Cena | Polenta con tofu e piselli | 130 g | 789 | 12 / 50 |
| Piadina integrale Prix | `8032974016123` | Cena | Piadina con polpette vegetali e cime di rapa | 100 g | 877 | 5 / 20 |
| Zuppa farro e legumi Coop | `8001120931580` | Cena | Zuppa con crostini dorati | 85 g | 520 | 8 / 35 |
| Gnocchi di patate Carrefour | `8012666059683` | Cena | Gnocchi con polpette vegetali | 190 g | 844 | 5 / 15 |
| Olive taggiasche Il Viaggiator Goloso | `8000633054588` | Cena | Polpette vegetali con piselli e carote | 25 g | 756 | 5 / 15 |
| Cioccolato fondente 50% Penny | `4388860692440` | Spuntino | Banana e cioccolato | 18 g | 197 | 2 / 2 |
| Patatine pepe e lime Snack Day | `4056489230915` | Spuntino | Edamame e snack croccante | 25 g | 296 | 3 / 3 |
| Ketchup Le Gusto | `4061459516852` | Cena | Burger vegetale con pomodoro e ketchup | 11 g | 552 | 8 / 20 |
| Succo e polpa di pesca Solevita | `20068714` | Spuntino | Succo di frutta e frutta a guscio | 180 ml | 229 | 2 / 2 |
| Burger Buns Prime Burger | `20836573` | Cena | Panino con tofu dorato alla senape | 85 g | 578 | 10 / 20 |

Il peso della zuppa Coop è a secco. La ricetta richiede acqua, pane e olio. Le olive si pesano sgocciolate. Quando il peso utile della confezione è sconosciuto, la lista riporta la quantità necessaria senza dedurre il numero di confezioni dal peso lordo. Per il panino si usa il peso del pezzo quando documentato, altrimenti una dose di ricetta. Il test di un multipack sintetico da 4 × 75 g usa un panino da 75 g.

## Esclusioni e prossimi controlli

Il [CSV esportabile](catalogo-esclusi.csv) contiene una riga per ciascun identificativo residuo. Aprirlo come UTF-8 con separatore punto e virgola e tenere la colonna EAN come testo per conservare gli zeri iniziali. Gli indicatori si riferiscono alla diagnosi di partenza, le cause alla verifica finale. La prima causa assegna ciascuna riga a un solo gruppo nella tabella. Il campo cause conserva gli altri blocchi riscontrati.

| Primo ostacolo o approfondimento necessario | Precedenti | Nuovi | Totale |
|---|---:|---:|---:|
| Funzione gastronomica non riconosciuta | 505 | 170 | 675 |
| Stato o resa non identificati | 362 | 98 | 460 |
| Denominazione insufficiente senza lista degli ingredienti | 435 | 0 | 435 |
| Base o tecnica di cottura incerta | 187 | 50 | 237 |
| Bevanda alcolica o riferimento da verificare | 211 | 0 | 211 |
| Condimento da caratterizzare | 105 | 41 | 146 |
| Conflitto nel controllo vegano | 89 | 48 | 137 |
| Uso della bevanda o del liquido incerto | 79 | 53 | 132 |
| Formato di spuntino non identificato | 80 | 17 | 97 |
| Preparato senza ricetta verificata | 64 | 27 | 91 |
| Prova o testo incompleto | 56 | 0 | 56 |
| Energia e macro da riconciliare | 25 | 30 | 55 |
| Consistenza o impiego del sostituto vegetale da verificare | 16 | 1 | 17 |
| Identità o variante da confermare | 8 | 0 | 8 |
| Integratore o funzione diversa da un alimento per il pasto | 3 | 2 | 5 |
| Forma riconosciuta ma controlli non superati | 2 | 2 | 4 |
| Prodotto da masticare | 0 | 2 | 2 |
| Cottura non garantita | 1 | 0 | 1 |

Su 64 schede risultano più controlli non superati. Per esempio, 56 associano un riferimento ad alcolici a un problema di coerenza nutrizionale e 2 presentano insieme un conflitto nel controllo vegano e un testo insufficiente.

I conflitti nel controllo vegano richiedono una rilettura, anche per possibili omonimie. Le categorie di revisione gastronomica classificano per parole chiave le schede rimaste senza una forma supportata. Sono ipotesi sul controllo successivo. Non attestano un rischio, una provenienza animale o l’impossibilità di usare il prodotto in cucina.

## Simulazioni

[Verifica delle settimane](../scripts/verify_menu.exs) con quattro semi per profilo, cucina sintetica e scorte iniziali vuote. Il terzo profilo vincola gli acquisti a Lidl. Il quarto impone 15 minuti per ogni occasione. I profili Esselunga e Tigros esprimono preferenze. Le colonne riportano medie per settimana e scostamenti energetici assoluti.

| Profilo | Pasti | Pasti con prodotti abilitati da MenuForms | Piatti diversi su 14 principali | Confezioni | Scostamento settimanale | Giorno più distante |
|---|---:|---:|---:|---:|---:|---:|
| 2.450 kcal, Esselunga e Tigros | 28 | 8,5 | 13,5 | 29,3 | 0,7% | 2,4% |
| 2.100 kcal, Esselunga e Tigros, 130 g proteine | 28 | 13,0 | 13,0 | 28,5 | 0,4% | 1,9% |
| 2.450 kcal, solo Lidl | 28 | 15,5 | 13,3 | 26,3 | 0,7% | 3,1% |
| 2.450 kcal, 15 minuti | 28 | 13,3 | 13,8 | 26,5 | 0,5% | 2,9% |

Tutti i 448 pasti hanno rispettato i limiti di tempo e negozio esaminati. In 201 era presente almeno una scheda con ruolo derivato. Le 16 settimane hanno fra 12 e 14 insiemi distinti di prodotti per i 14 pasti principali. Le differenze di sole quantità non contano come varietà. Scostamento massimo dell’energia settimanale 1,3%, giornaliera 4,4%. Il minimo giornaliero di proteine è stato l’88% dell’obiettivo. I vincoli di tempo e negozio sono rigidi. I traguardi nutrizionali rimangono obiettivi di ottimizzazione.

I [test delle sostituzioni](../test/dispensa/menu_forms_test.exs) usano anche la ricerca reale per codice, un veto personale e un burger preparabile con le scorte. Con tutti gli ingredienti disponibili la spesa è vuota. Se manca 1 g di ketchup, si compra una confezione e si conserva il residuo dopo la prenotazione.

## Altri controlli locali

Con Elixir 1.19.4, Erlang 27.3.4 e PostgreSQL 17.7 isolato sono passati 931 test. Durante la suite un processo ausiliario di `Imports.LocalImage` ha segnalato una tabella ETS già eliminata. Una seconda esecuzione in serie dei 23 test su immagini, ricette e forme è passata senza riprodurre la segnalazione. Il codice di elaborazione delle immagini è rimasto invariato.

Su Chrome a 375 px sono stati controllati accesso errato, ricerca vuota e apertura delle schede di zuppa, patatine e ketchup. La scheda mostra le dosi indicative di 75 g a secco, 25 g e 15 g rispettivamente. Le dosi di ricetta possono cambiare dopo il porzionamento. Un timeout durante le navigazioni rapide con il pool di test SQL Sandbox non si è riprodotto con il normale pool Ecto sull’identico database sintetico.

## Metodo e riproducibilità

[verify_off.exs](../scripts/verify_off.exs) usa una cucina sintetica con piano confermato, senza negozi vincolanti, scorte, preferenze o limite di tempo. Verifica prima il filtro del pianificatore. Per ogni prodotto proponibile chiede a `Kitchen.ideas` fino a 18 sostituzioni per occasione con il prodotto richiesto, fino al primo successo. Controlla quantità effettive dopo il porzionamento, pezzi, intervalli specifici per i ruoli più delicati, sufficienza energetica per l’occasione, compatibilità degli ingredienti, istruzioni e tempi. Conserva ingredienti, passi e dosi nel JSONL. Una proposta dimostra un impiego possibile. La verifica automatica di nomi e istruzioni non equivale a una degustazione o a una revisione umana di ogni etichetta.

Per ripetere il confronto si usa lo stesso script su due copie del progetto con dipendenze disponibili, una a `27c1e04` e l’altra aggiornata. Eseguire dalla radice della copia aggiornata, impostando `BASE` al percorso della copia di partenza già preparata. Non servono database, sessioni reali, servizi di valutazione o rete durante l’analisi.

```sh
export MIX_ENV=test
mkdir -p tmp/copertura
ROOT="$PWD"
(cd "$BASE" && mix run --no-start "$ROOT/scripts/verify_off.exs" "$ROOT/tmp/copertura/prima.jsonl" --all)
mix run --no-start scripts/verify_off.exs tmp/copertura/dopo.jsonl --all
mix run --no-start scripts/menu_report.exs tmp/copertura/prima.jsonl tmp/copertura/dopo.jsonl tmp/copertura/catalogo
mix run --no-start scripts/verify_menu.exs --seeds 4
```

[menu_report.exs](../scripts/menu_report.exs) produce i file `catalogo-tutti.csv` e `catalogo-esclusi.csv`. Verifica che gli ID coincidano e segnala come regressione qualsiasi piatto raggiungibile prima che non abbia più alcuna proposta valida.
