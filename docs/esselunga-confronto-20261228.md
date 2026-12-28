# Esselunga · controllo del 28 dicembre 2026

Il [campione](esselunga-sol-20261228.jsonl) comprende tutte le 7.533 righe della tabella products ordinate per product_id. Tre agenti GPT-6.2-Sol hanno elaborato 2.511 schede ciascuno con regole locali scritte per la revisione e lettura dei riepiloghi. Su 301 casi hanno approfondito le sezioni delle etichette disponibili. La prima valutazione ha preceduto il confronto con Dispensa. La selezione per l’approfondimento comprendeva esiti discordanti e casi dubbi, senza fornire il verdetto dell’importatore ai revisori. Il campo detail distingue questi casi. Per 7.232 schede la valutazione si basa sui riepiloghi. Le impronte identificano i dati esaminati. Il confronto misura la concordanza sul lotto usato per migliorare le regole e non equivale a una certificazione indipendente.

## Confronto sulla sola Esselunga

La base di confronto è l’import dopo il rebase e il primo intervento su Eurospin, prima delle modifiche guidate dal campione Esselunga. Il campo before conserva quella rilevazione. I gruppi includono le associazioni a prodotti esistenti. Le schede con sola destinazione recipe_only sono conteggiate tra le manuali.

| Impiego | Prima | Sol | Dopo |
|---|---:|---:|---:|
| Automatica | 2.723 | 3.117 | 2.747 |
| Manuale | 512 | 139 | 533 |
| Da completare | 647 | 647 | 606 |
| Esclusa | 3.651 | 3.630 | 3.647 |

| Differenze con Sol | Prima | Dopo |
|---|---:|---:|
| Verdetto | 533 | 474 |
| Impiego | 1.068 | 1.025 |
| Tabella | 860 | 815 |
| Conservazione | 3.181 | 2.638 |

Le differenze si sovrappongono. Una diversa causa di esclusione conta come differenza di verdetto. Per la conservazione contano anche i casi in cui manca un dato esplicito e Sol ha fatto una stima. Per la tabella contano la base di misura e le verifiche sul formato. Sol può considerare leggibile una tabella che si riferisce a una preparazione diversa.

Sol ha indicato 3.903 compatibili, 3.412 con ingredienti animali, 64 incerti e 154 esclusi per altri motivi. Dei 3.903 compatibili, 3.870 vengono accettati. Entrano 30 che prima restavano fuori, mentre due preparati per bevande sono esclusi in base alla denominazione «complemento alimentare». Nessuna scheda giudicata animale o incerta è accettata. Restano 16 casi che Sol esclude per destinazione, fra gomme, lecca-lecca e ghiaccio. Nessuno entra nei menù automatici.

## I 25 passaggi all’uso automatico

La prova utilizza il catalogo congiunto con vincolo Esselunga. Le quantità si riferiscono al singolo prodotto. Il motore ha generato un pasto per ciascuna delle 25 referenze. I carciofi con gambo, precedentemente automatici, provengono dalla gastronomia e mancano di composizione.

| Riga | Prodotto | Prima | Pasto e porzione |
|---:|---|---|---|
| 929 | biscopan Farro Gallette con Semi di Zucca, Sesamo, Lino e Avena 200 g | Da completare | Edamame e gallette · 25 g |
| 1215 | FITNESS Protein Cacao Barrette di Cereali al Cacao 4 pezzi da 20g | Da completare | Barretta e pompelmo · 80 g |
| 2071 | Esselunga Eritritolo 400 g | Da completare | Tortino morbido alla banana e cacao con eritritolo · 6 g |
| 2075 | Eridania Eritritolo Bio 270 g | Da completare | Tortino morbido alla banana e cacao con eritritolo · 6 g |
| 2091 | Dietor Eritritolo 40 Bustine 112 g | Da completare | Tortino morbido alla banana e cacao con eritritolo · 6 g |
| 2280 | Esselunga Caffè solubile per latte 100 g | Esclusa | Tazza calda con biscotti · 5 g |
| 2511 | Hero Light Ciliegie Rosse 280 g | Da completare | Pane con crema di arachidi e confettura · 30 g |
| 2705 | Smart Caramelle dure gusto menta 500 g | Esclusa | Cocco e mango e caramelle · 9 g |
| 2882 | Vanini fondente 82% con note di rhum 100 g | Esclusa | Banana e cioccolato · 18 g |
| 3246 | Oatly! Bevanda Barista Edition 1 L | Esclusa | Frullato di mela con proteine di soia · 250 ml |
| 3263 | Matt Avena Menta 500 ml | Esclusa | Frullato di banana con proteine di soia · 250 ml |
| 3908 | Cannamela Origano Foglie 10 g | Da completare | Legumi speziati su pane caldo · 1 g |
| 4217 | Maille Senape all'Antica 210 g | Esclusa | Panino con tofu dorato alla senape · 11 g |
| 4395 | Kikkoman Poke Sauce 250 ml | Esclusa | Patate al forno con tofu e salsa a parte · 18 ml |
| 4472 | Suzi Wan Noodles Ramen Gusto BBQ alla Coreana 320 g | Esclusa | Noodles precotti con salsa con semi di girasole · 160.0 g |
| 4731 | Neri Misto Funghi con porcini 290 g | Da completare | Tofu con verdure miste e basmati · 200 g |
| 5098 | Campobasso Mandorle 1000 g | Da completare | Yogurt vegetale con avena, kiwi e mandorle · 14 g |
| 5099 | MonteRé Prugne Secche Molto Grandi con nocciolo 500 g | Da completare | Frutta a guscio e frutta essiccata · 30 g |
| 5141 | Campobasso Mandorle Sgusciate 150 g | Da completare | Yogurt vegetale con avena, banana e mandorle · 14 g |
| 5425 | Condorelli Latte di mandorla classico 1000 ml | Da completare | Frullato di pompelmo con proteine di soia · 250 ml |
| 7039 | Orti Della Contessa Giardiniera "del Bronzo" in olio 320 g | Da completare | Tofu e sottaceti con pane in padella · 120 g |
| 7040 | Orti Della Contessa Giardiniera "del Bronzo" in olio 570 g | Da completare | Tofu e sottaceti con pane in padella · 120 g |
| 7043 | Dai campi alla tavola Piselli Stufati con cipolla rossa 200 g | Esclusa | Pasta con legumi in umido e piselli · 220 g |
| 7046 | Orti Della Contessa Peperonata 320 g | Da completare | Tempeh con peperoni e basmati · 160 g |
| 7389 | Broccoletto pugliese confezionati 500 g | Esclusa | Tofu con broccoli e basmati · 300 g |

## Compatibili secondo Sol, esclusi da Dispensa

Le prime due colonne identificano la scheda nell’estrazione. La colonna finale mostra l’effetto di incrociare le cinque insegne. Un’esclusione per duplicato indica più identità esistenti da riconciliare.

| Riga | Prodotto | Solo Esselunga | Cinque insegne |
|---:|---|---|---|
| 1100 | Inessence Honey Mustard Potato Crisps 125 g | Composizione o denominazione da chiarire | Composizione o denominazione da chiarire |
| 1178 | Enervit Power Time Outdoor Bar Blueberry & Nuts 30 g | Automatica | Destinazione |
| 1374 | Enervit 100% Plant Protein Cocoa Flavour 800 g | Destinazione | Destinazione |
| 1410 | Enervit Protein Pasto smart Crunchy Dark 55 g | Automatica | Destinazione |
| 1425 | Enervit Oat Bar Energy Oat & Chocolate Chip 50 g | Automatica | Destinazione |
| 1437 | HiPP Biologico Frutta Frullata Mela, banana e fragola 90 g | Destinazione | Destinazione |
| 1439 | HiPP Biologico Frutta & Verdura Frullata Mela, carota, mango e banana 90 g | Destinazione | Destinazione |
| 1440 | HiPP Biologico Carote e Lenticchie Omogeneizzato 2 x 80 g | Destinazione | Destinazione |
| 1441 | HiPP Biologico Pera Williams Omogeneizzato 2 x 80 g | Destinazione | Destinazione |
| 1443 | HiPP Biologico Frutta Frullata Pera e Mela 90 g | Destinazione | Destinazione |
| 1445 | HiPP Biologico Frutta Frullata Mela 90 g | Destinazione | Destinazione |
| 1447 | Plasmon semplicemente bio mela, carota, arancia e limone 100 g | Destinazione | Destinazione |
| 1448 | HiPP Biologico Pappa Completa Risottino Cremoso con Verdure e Ceci 220 g | Destinazione | Destinazione |
| 1449 | HiPP Biologico Pappa Completa Crema di Riso con Lenticchie e Verdure 190 g | Destinazione | Destinazione |
| 1450 | HiPP Biologico Crema di Cereali Riso 200 g | Manuale | Destinazione |
| 1451 | HiPP Biologico Crema di Cereali Mais e tapioca 200 g | Manuale | Destinazione |
| 1452 | HiPP Biologico Crema di Cereali Multicereali 200 g | Manuale | Destinazione |
| 1453 | HiPP Biologico Crema di Cereali Semolino di Grano 200 g | Manuale | Destinazione |
| 1458 | alce nero Omogeneizzato di Verdure Miste 2 x 80 g | Destinazione | Destinazione |
| 1459 | alce nero Omogeneizzato di Lenticchie, Carote e Zucca 2 x 80 g | Destinazione | Destinazione |
| 1462 | alce nero Mela Pera Fragola 100 g | Manuale | Destinazione |
| 1467 | Plasmon semplicemente bio mela, fragola, lampone 100 g | Destinazione | Destinazione |
| 1468 | Plasmon semplicemente bio paff mais e miglio 15 g | Destinazione | Destinazione |
| 1474 | MELLIN Anellini di Mais, Disney Mickey Mouse, Snack Biologico, Senza Glutine, adatto dai 12 mesi 15g | Destinazione | Destinazione |
| 1475 | MELLIN Merenda - Snack Biologici, MiniCrock Pomodoro e Rosmarino 30g | Destinazione | Destinazione |
| 1476 | MELLIN Piselli, Zucchine e Carote omogeneizzato 2 x 130 g | Destinazione | Destinazione |
| 1477 | MELLIN Pouff con Ceci, Disney LaCaricaDei101, Snack Biologico, Senza Glutine, adatto dai 12 mesi 20g | Destinazione | Destinazione |
| 1898 | Lindt Budino Preparato per dolci Cioccolato al latte 95 g | Composizione o denominazione da chiarire | Composizione o denominazione da chiarire |
| 2328 | Sir Winston Tea Bridgerton Caramello e Panna Tè Nero Aromatizzato 20 x 1,75 g | Composizione o denominazione da chiarire | Composizione o denominazione da chiarire |
| 2408 | Twinings Camomilla Collection Confezione assortita con 5 diverse camomille 20 filtri 26 g | Composizione o denominazione da chiarire | Composizione o denominazione da chiarire |
| 2499 | Zuegg Zero Zuccheri Aggiunti* Mirtilli Neri 220 g | Più schede con lo stesso codice | Più schede con lo stesso codice |
| 2502 | Zuegg I frutteti di Oswald Zuegg Zero Residui° 100% da Frutta* Frutti di Bosco 230 g | Più schede con lo stesso codice | Più schede con lo stesso codice |
| 2884 | Mon Chéri 5 pezzi 52,5 g | Alcol | Alcol |
| 2901 | Zàini Boero Ciliegia e Liquore 187 g | Alcol | Alcol |
| 2974 | Mon Chéri 16 pezzi 168 g | Alcol | Alcol |
| 2976 | Mon Chéri 30 pezzi 315 g | Alcol | Alcol |
| 3889 | Iposal Sale iposodico iodato 200 g | Informazioni insufficienti | Informazioni insufficienti |
| 3897 | Céréal Novosal Sale iposodico iodato per il controllo dell'ipertensione - 300g | Informazioni insufficienti | Informazioni insufficienti |
| 5420 | L'Angelica Waterstick Tè alla Pesca Sgonfia e Drena 12 x 2 g | Destinazione | Destinazione |
| 5421 | L'Angelica Waterstick Té Matcha Antiossidante 12 x 2 g | Destinazione | Destinazione |
| 7515 | Treccia tris confezionata 500 g | Informazioni insufficienti | Informazioni insufficienti |

## Dalle cinque fonti al pasto

Tra le schede Esselunga, la procedura con le cinque insegne produce 2.756 candidati automatici. Al caricamento del catalogo, 2.748 hanno generato un pasto con vincolo Esselunga. Cinque conservano una tabella precedente e rimangono manuali, tre corrispondono a un’identità nota senza un collegamento al negozio confermato. Due ulteriori schede da completare hanno una tabella preesistente utilizzabile. Il totale effettivo è **2.750 prodotti del campione con un pasto verificato**. Il tofu vellutato richiede la conferma del frullatore.

| Riga | Scheda da riconciliare | Esito |
|---:|---|---|
| 1368 | NamedSport Total Energy Fruit Bar> pistachio 35 g | Associazione da verificare |
| 2150 | Caffè Corsini Gran Riserva Cremoso 100 Capsule compatibili con macchine Nespresso* 520 g | Tabella precedente, uso manuale |
| 2159 | Esselunga Macinato per espresso espresso bar 2 x 250 g | Tabella precedente, uso manuale |
| 2181 | Lavazza A Modo Mio Decaf Classico 36 Capsule 270 g | Tabella precedente, uso manuale |
| 2216 | Segafredo Zanetti Espresso Casa in Grani 1000 g | Tabella precedente, uso manuale |
| 2494 | Zuegg Zero Zuccheri Aggiunti* Albicocche, Fragole, Frutti di Bosco, Pesche 4 x 20 g | Associazione da verificare |
| 4403 | Kikkoman Salsa di Soia a Tasso Ridotto di Sale150 ml | Associazione da verificare |
| 7330 | Esselunga Clementine 2 kg | Tabella precedente, uso manuale |

Per il dettaglio di ogni singola scheda, il [confronto ripetibile](../scripts/esselunga_benchmark.py) produce un CSV con gli esiti, i ruoli, il problema nutrizionale e il pasto, come descritto nel [README](../README.md).
