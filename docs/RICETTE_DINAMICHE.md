# Ricette dinamiche · prima verifica del 21 dicembre 2026

Il [requisito nel passaggio di consegne](CODEX_HANDOFF.md) è rendere utilizzabili i nuovi prodotti nelle proposte automatiche. Il primo sviluppo copre due famiglie di piatti da assemblare. Le [62 ricette curate](../priv/recipes.json) restano disponibili.

## Modelli e limiti

[DynamicRecipes](../lib/dispensa/dynamic_recipes.ex) riconosce un insieme ristretto di nomi italiani e controlla ingredienti, unità in grammi, fonte e coerenza di energia e macro nel catalogo condiviso. Applica la stessa verifica di idoneità vegana del planner. Scarta duplicati, prodotti personali, alimenti da cuocere e classificazioni insufficienti. Una scheda con il solo marchio vegan senza ingredienti può restare nel catalogo senza entrare in questi modelli. Una stima resta segnalata nell'editor.

| Famiglia | Porzione di partenza | Tecnica e tempi indicativi |
|---|---|---|
| Colazione | 200 g di yogurt di soia o soia fermentata, 65 g di granola o muesli, 100 g di mela, banana o lamponi | Frutta preparata al momento e cereali aggiunti per ultimi. 3 min attivi e totali. Le basi al mango o ai frutti di bosco escludono cereali al cacao, cioccolato o caffè. |
| Bowl a pranzo o cena | 160 g di quinoa o basmati cotti, 140 g di ceci o lenticchie già pronti, 100 g di pomodorini, 50 g di hummus, eventualmente 100 g di edamame già cotti | Assemblaggio a freddo e condimento cremoso. 5 min attivi e totali. Le quantità dei legumi sono sgocciolate. Rispettare sempre la preparazione in etichetta. |

Per ciascun ruolo essenziale si considerano al massimo quattro prodotti, ordinati per disponibilità, voti, scorte, negozi, data di ingresso e identificativo. Si considera un solo prodotto per il complemento facoltativo. A parità di nome del piatto si conserva una variante. Il limite di 12 candidati per famiglia privilegia la rapidità e può omettere combinazioni valide. I candidati esclusi possono servire a spiegare un vuoto. Il planner controlla le quantità definitive prima di proporre un piatto, anche per la sostituzione con sole scorte.

Le [porzioni](../lib/dispensa/portions.ex) automatiche dinamiche restano tra il 70% e il 130% dei grammi di partenza per ingrediente. Obiettivi e punteggi non cambiano. Il planner esistente valuta le porzioni, i nutrienti, le confezioni, le scorte e, nei flussi che già le considerano, le scadenze. Un prodotto idoneo può non essere selezionato. Le nuove ricette sono compatibili con Zero cucina, Veloce e Qualsiasi. Con calma continua a usare le ricette curate.

Ogni variante ha un identificativo derivato da famiglia, versione, prodotti e quantità base. Cambiando preparazione o tempi occorre incrementare la versione. L'archivio privato della cucina conserva la ricetta scelta con nome, ingredienti, istruzioni e tempi. Le quantità adattate sono nel pasto. I voti seguono la variante. Le ricette archiviate fuori selezione restano leggibili ma non tornano tra le proposte solo perché salvate. Le schede nutrizionali continuano a essere lette per ID dal catalogo condiviso che conserva gli identificativi storici. Non viene duplicata l'intera etichetta.

## Fonti consultate

Verifica delle pagine pubbliche il 21/12/2026. Per ciascuna fonte l'autore è quello indicato nei dati strutturati della pagina. Nessuna licenza aperta per il riuso integrale è stata verificata. Si sono usati solo spunti generali, con istruzioni originali e nutrienti ricalcolati. Nessun testo, fotografia o archivio è stato importato nell'app.

| Pagina e autore | Riscontro | Adattamento |
|---|---|---|
| [Granola vegana fatta in casa](https://www.vegolosi.it/ricette-vegane/granola-vegana-fatta-in-casa/) · Vegolosi.it, 23/01/2017 | Ricetta vegana, dosi in grammi, 15 min di preparazione e 30 di cottura. Suggerisce l'abbinamento con yogurt vegetale. Nessun dato nutrizionale usato. | Granola già pronta e frutta fresca. I 3 min non includono la produzione della granola. |
| [Protein-Packed Lentil & Quinoa Salad](https://www.pickuplimes.com/recipe/protein-packed-lentil-quinoa-salad-208) · Pick Up Limes, 31/01/2018 | Piatto vegetale con quinoa, legumi e possibili sostituzioni. Misure domestiche e grammi, 10 min di preparazione e 15 di cottura. Energia e proteine per porzione dichiarate. | Cereali e legumi già cotti, hummus e pomodorini. Edamame come opzione per aumentare l'apporto proteico. |
| [Insalata di farro autunnale](https://www.cucinabotanica.com/ricette/insalata-di-farro-autunnale/) · Cucina Botanica, data di pubblicazione non accertata | Abbinamento vegetale cereale, ceci già cotti e verdure. Dosi in grammi e pezzi, 30 min totali. Nessun valore nutrizionale trasferito. | Si mantiene il contrasto tra cereale, legumi e verdura, con prodotti pronti e senza tostatura. Il modello non include farro da cuocere. |

Queste pagine documentano tecniche e combinazioni. Non certificano i prodotti selezionati, l'idoneità individuale o il gusto di ogni variante. Eventuali importazioni richiedono una verifica distinta dei diritti.

## Misure locali

Sul catalogo incluso di 631 prodotti, con cucina iniziale del proprietario, si ottengono 12 colazioni e 12 bowl con nomi distinti per famiglia. Prima dell'adattamento, gli intervalli osservati sono 438–530 kcal e 14,9–24,8 g di proteine per le colazioni, 453–744 kcal e 16,4–31,8 g per le bowl. Sono calcoli sugli alimenti del campione, non target.

Con Lidl, Esselunga e Tigros esclusivi, settimana del 21/12/2026, impostazione unica e nessuna scorta o voto, il menù ha sempre 28 pasti. I piatti distinti sono contati per identificativo.

| Modalità | Colazioni dinamiche | Bowl dinamiche | Piatti distinti su 28 |
|---|---:|---:|---:|
| Qualsiasi | 0 | 0 | 12 |
| Zero cucina | 2 | 3 | 8 |
| Veloce | 4 | 2 | 12 |
| Con calma | 0 | 0 | 6 |

La ripetitività resta da valutare su più profili e settimane. L'assenza di selezioni dinamiche in Qualsiasi in questo campione dipende dalla graduatoria complessiva. Nessuna quota garantisce la selezione di un piatto dinamico.

Tempi orientativi della VM di sviluppo con altri test in corso, senza DB o rete nel tratto misurato. Mediana di 11 esecuzioni con `:timer.tc/1` dopo un riscaldamento, catalogo già in memoria. `DynamicRecipes.candidates/2` impiega 14 ms. Con `Planner.portion_plan/3`, preferenze iniziali e seed 1, il confronto fra sole ricette curate e ricette curate più generazione tramite `DynamicRecipes.expand/3` dà circa 51 e 79 ms a porzioni base, 136 e 200 ms con porzioni adattive. Non sono tempi di caricamento della pagina o misure di produzione.

### Controllo con obiettivi sintetici e porzioni adattive

Sono stati generati altri 48 menù con il medesimo filtro esclusivo, per quattro settimane indipendenti a partire dal 21/12/2026, nelle quattro modalità. Tre profili di prova hanno rispettivamente 1800, 2400 e 3000 kcal, 90, 130 e 150 g di proteine, 60, 80 e 100 g di grassi e il resto dell'energia da carboidrati. In tutti i casi sono stati verificati 28 pasti, nessun articolo fuori filtro, idoneità alle proposte automatiche, tipo di pasto e modalità corretti. Sono dati tecnici sintetici, senza valore di raccomandazione individuale.

| Modalità | Piatti distinti per settimana | Pasti dinamici per settimana |
|---|---:|---:|
| Qualsiasi | 14–22 | 2–16 |
| Zero cucina | 11–19 | 10–19 |
| Veloce | 14–21 | 8–18 |
| Con calma | 6 | 0 |

La ripetitività è più evidente in Con calma. Due varianti con identificativi diversi possono inoltre avere un gusto simile. La verifica automatica non sostituisce l'assaggio. Prima di ampliare il repertorio conviene controllare varietà per famiglia e qualità delle preparazioni con cottura.
