defmodule Dispensa.DynamicRecipes.Preparations do
  @moduledoc """
  Complete formulas. No optional ingredients, including when using stock.
  Amounts refer to the product as measured before following the steps.
  """
  @recipes [
    {"lasagne-legumi", 18, 60, [lasagne: 80, sauce: 200, legume: 130, cooking_cream: 75],
     "Lasagne al ragù di legumi",
     [
       "Pesa le sfoglie a secco. Se la confezione richiede di sbollentarle, lessale e stendile separate su un telo.",
       "Scola e sciacqua i legumi già cotti. Schiacciali e falli sobbollire con il pomodoro. Aggiungi acqua quanto basta per mantenere il ragù fluido.",
       "Copri il fondo della teglia di sugo. Alterna sfoglie, ragù e crema vegetale, coprendo bene i bordi. Cuoci nel forno preriscaldato per il tempo e alla temperatura indicati sulla pasta. Verifica che sia tenera e fai riposare cinque minuti."
     ]},
    {"lasagne-zucca", 20, 65,
     [fresh_lasagne: 125, squash: 200, tofu: 105, cooking_cream: 80, oil: 6],
     "Lasagne fresche con crema di zucca e tofu",
     [
       "Pesa la polpa di zucca pulita. Cuocila a cubetti con poca acqua finché tenera. Se è surgelata segui la confezione.",
       "Frulla la zucca con la crema vegetale, allungando con acqua calda per ottenere una salsa fluida. Sbriciola il tofu e rosolalo nell’olio.",
       "Prepara la sfoglia fresca secondo la confezione, sbollentandola se necessario. Alterna in teglia salsa, sfoglie e tofu. Copri ogni bordo con la salsa e cuoci nel forno preriscaldato secondo le indicazioni della pasta, finché tenera."
     ]},
    {"cannelloni-tofu", 20, 60, [cannelloni: 80, tofu: 150, sauce: 200, oil: 6],
     "Cannelloni di tofu al pomodoro",
     [
       "Pesa i cannelloni secchi e sbollentali se richiesto. Sbriciola il tofu e rosolalo nell’olio.",
       "Scalda il pomodoro e mantienilo fluido con poca acqua. Mescolane due cucchiai al tofu e farcisci i cannelloni.",
       "Disponili in teglia sul sugo, coprili completamente con il resto del pomodoro e cuoci nel forno già caldo secondo la confezione fino a completa cottura della pasta."
     ]},
    {"zucca-legumi", 12, 35, [squash: 220, legume: 160, bread: 80, oil: 7],
     "Vellutata di zucca e legumi con crostini",
     [
       "Pesa la polpa pulita di zucca. Tagliala a cubetti e cuocila con acqua a filo finché morbida. Per la zucca surgelata segui la confezione.",
       "Sgocciola e risciacqua i legumi cotti. Scaldali con la zucca e frulla, regolando la densità con poca acqua. Servi con il pane tostato a cubetti e l’olio."
     ]},
    {"zucca-rosolata", 10, 25, [roasted_squash: 180, tofu: 130, oil: 6, bread: 75],
     "Tofu dorato con zucca calda e pane tostato",
     [
       "Scalda la zucca in padella, rispettando la cottura indicata anche per il prodotto surgelato.",
       "Taglia a cubetti il tofu, rosolalo in padella con l’olio e servilo con la zucca e il pane tostato."
     ]},
    {"udon-saltati", 12, 20, [udon: 170, tofu: 120, carrot: 100, soy_sauce: 10, oil: 5],
     "Noodles saltati con tofu e carote",
     [
       "Lava le carote e tagliale a bastoncini. Tampona il tofu, taglialo a cubetti e rosola entrambi nell’olio.",
       "Prepara i noodles secondo la confezione, scolali se necessario e saltali in padella con le verdure, il tofu e la salsa di soia."
     ]},
    {"involtini-carta-riso", 18, 25,
     [rice_paper: 40, tofu: 150, carrot: 100, salad: 60, soy_sauce: 10, oil: 5],
     "Involtini freschi di carta di riso con tofu e verdure",
     [
       "Tampona il tofu, taglialo a bastoncini e rosolalo nell’olio fino a doratura. Lava la carota e l’insalata, asciugale e tagliale a strisce sottili.",
       "Pesa la carta di riso in fogli interi. Bagnane uno alla volta secondo la confezione e stendilo su un telo umido.",
       "Metti al centro un po’ di tofu, carota e insalata; ripiega i bordi e arrotola. Ripeti fino a esaurire i fogli e servi con la salsa di soia."
     ]},
    {"tacos-croccanti", 12, 30,
     [taco_shell: 45, legume: 120, tofu: 100, tomato: 80, oil: 5, soffritto: 25],
     "Tacos croccanti con legumi, tofu e pomodoro",
     [
       "Pesa i gusci di mais interi e scaldali nel forno già caldo seguendo temperatura e tempo indicati sulla confezione.",
       "Sgocciola e risciacqua i legumi già cotti. Trita gli ortaggi del soffritto se interi e falli appassire nell’olio. Aggiungi il tofu sbriciolato e fallo dorare. Unisci i legumi e il pomodoro tagliato (lavalo se fresco, oppure usa quello in conserva sgocciolato) e scalda insieme.",
       "Farcisci i gusci subito prima di servire. Accompagna con il ripieno rimasto e il pomodoro."
     ]},
    {"legumi-agrumi", 10, 10, [citrus_pulp: 12, legume: 180, salad: 100, bread: 85, oil: 7],
     "Insalata di legumi agli agrumi con pane",
     [
       "Lava l’agrume, togli buccia, albedo e semi. Pesa la sola polpa edibile, sminuzzala e raccogli il succo che rilascia.",
       "Sgocciola e risciacqua i legumi già cotti. Lava e asciuga le foglie di insalata, poi mescola con legumi, polpa, succo e olio. Accompagna con il pane."
     ]},
    {"tofu-balsamico", 10, 15, [glaze: 8, tofu: 140, salad: 100, bread: 85, oil: 6],
     "Insalata di tofu dorato e crostini al balsamico",
     [
       "Lava e asciuga l’insalata. Tosta il pane a dadini. Rosola il tofu a cubetti nell’olio fino a doratura.",
       "Riunisci tofu, crostini e insalata e completa con un filo di crema di balsamico."
     ]},
    {"frittata-miscela-ceci", 10, 20, [frittata_mix: 60, bread: 70, salad: 100, oil: 15],
     "Frittata di ceci in padella con insalata e pane",
     [
       "Mescola il preparato a secco prima di pesarlo. Stempera con acqua nella proporzione in etichetta (75 ml per 60 g se indica 150 ml per 120 g). Incorpora quasi tutto l’olio.",
       "Ungi una padella antiaderente piccola con l’olio rimasto. Versa la pastella, copri e cuoci senza mescolare circa quattro minuti per lato o più a lungo se richiesto in etichetta, fino a completa cottura al centro.",
       "Lava e asciuga l’insalata e servila con la frittata e il pane tostato."
     ]},
    {"strapazzato-vegetale", 9, 15, [egg_mix: 30, bread: 80, tomato: 140, oil: 7],
     "Strapazzato di lenticchie con pane e pomodori",
     [
       "Pesa il preparato a secco e stemperalo con la quantità di acqua fredda indicata sulla busta. Monta con la frusta fino a eliminare i grumi.",
       "Scalda l’olio in padella, versa il composto e mescola fino a completa cottura secondo etichetta. Accompagna con pane tostato e pomodori lavati e affettati."
     ]},
    {"pasta-grattugiato", 9, 22, [pasta: 85, sauce: 120, grated: 10, oil: 6],
     "Pasta al pomodoro con grattugiato vegetale",
     [
       "Scalda il pomodoro con l’olio. Lessa la pasta secondo la confezione, scolala e saltala nel sugo.",
       "Se è in pezzi, grattugia al momento il grattugiato vegetale e aggiungilo sulla pasta prima di servire."
     ]},
    {"crostoni-filanti", 8, 15, [melting_slice: 50, bread: 100, tomato: 120, oil: 5],
     "Crostoni filanti al pomodoro",
     [
       "Lava i pomodori, tagliali e distribuiscili sul pane con un filo d’olio. Copri con il filante vegetale a fettine.",
       "Scalda in forno o in padella con il coperchio finché il pane è croccante e il filante è ben caldo. Segui i tempi in etichetta."
     ]},
    {"piada-cremosa", 7, 10, [soft_cheese: 50, wrap: 100, salad: 55, tomato: 85],
     "Piadina con crema vegetale e insalata",
     [
       "Lava i pomodori e l’insalata. Affetta i pomodori e asciuga le foglie.",
       "Scalda la piadina su entrambi i lati, spalma la crema vegetale o sbriciolala se compatta. Farcisci con le verdure e arrotola."
     ]},
    {"ragu-macinato", 12, 35, [plant_mince: 110, pasta: 80, sauce: 150, oil: 6],
     "Pasta al ragù di macinato vegetale",
     [
       "Rosola il macinato nell’olio, sgranandolo. Unisci il pomodoro e porta a completa cottura secondo confezione.",
       "Lessa la pasta, scolala e falla insaporire nel ragù."
     ]},
    {"miso-tofu", 10, 20, [miso: 10, tofu: 130, carrot: 100, bread: 80],
     "Zuppa di miso, tofu e carote con crostini",
     [
       "Taglia la carota lavata a fettine e il tofu a cubetti. Fai sobbollire in 300 ml d’acqua finché le carote sono tenere. Tosta il pane a dadini.",
       "A fuoco spento stempera il miso in poco brodo, uniscilo alla zuppa e servi con i crostini."
     ]},
    {"patate-mantecate", 12, 45, [margarine: 10, potatoes: 270, legume: 170],
     "Patate schiacciate con legumi caldi",
     [
       "Lava, pela e taglia le patate, poi lessale finché tenere. Tieni da parte un po’ di acqua di cottura.",
       "Schiacciale con la margarina vegetale e poca acqua calda. Scola, risciacqua e scalda i legumi già cotti e servili sulle patate."
     ]},
    {"riso-fagioli-soffritto", 12, 35, [rice: 80, legume: 145, broth: 300, soffritto: 35, oil: 7],
     "Riso e legumi al brodo vegetale",
     [
       "Scalda il brodo vegetale pronto. Pesa il riso secco e scola e sciacqua i legumi già cotti.",
       "Trita gli ortaggi del soffritto se interi. Falli appassire nell’olio in casseruola, rispettando le indicazioni della confezione per i surgelati.",
       "Aggiungi il riso e cuocilo versando il brodo caldo poco alla volta. Se necessario prosegui con acqua calda per il tempo richiesto dal riso. Unisci i legumi negli ultimi minuti e servi caldo."
     ]},
    {"brodo-vegetale", 8, 25, [broth: 300, small_pasta: 60, legume: 150, oil: 5],
     "Pastina in brodo vegetale con legumi",
     [
       "Porta a bollore il brodo pronto, aggiungendo acqua se indicato. Cuoci la pastina per il tempo richiesto.",
       "Aggiungi i legumi già cotti sgocciolati, falli scaldare e completa con olio a crudo."
     ]},
    {"konjac-tofu", 12, 20, [konjac: 170, tofu: 150, oil: 8, soy_sauce: 8, carrot: 100],
     "Konjac saltato con tofu e carote",
     [
       "Scola e sciacqua il konjac, pesalo sgocciolato e cuocilo secondo confezione.",
       "Lava e taglia le carote a bastoncini. Rosolale con tofu a cubetti e olio. Salta insieme al konjac e condisci con salsa di soia."
     ]},
    {"noodles-brodo", 10, 20, [noodle_soup: 70, tofu: 130, carrot: 80],
     "Noodles in brodo con tofu e carote",
     [
       "Pesa a secco i noodles con il loro condimento in proporzione. Pulisci e taglia finemente le carote, riduci il tofu a cubetti.",
       "Porta a bollore la quantità d’acqua indicata per la porzione e unisci carote e tofu.",
       "Fai sobbollire finché le carote sono tenere. Aggiungi i noodles col loro condimento e completa la cottura secondo etichetta."
     ]},
    {"minestra-pasta-legumi", 8, 25, [pasta_soup: 45, legume: 150, bread: 45, oil: 5],
     "Minestra di pasta e legumi con crostini",
     [
       "Mescola il preparato per distribuire il condimento e pesa la porzione a secco. Cuocila usando solo la quantità d’acqua indicata sulla confezione.",
       "Scola e sciacqua i legumi già cotti. A fine cottura uniscili alla minestra e scaldali per qualche minuto.",
       "Tosta il pane e taglialo a dadini. Servi la minestra con i crostini e l’olio a crudo."
     ]},
    {"sabbioso", 12, 25, [crumbs: 15, tofu: 150, oil: 8, bread: 70, tomato: 100],
     "Tofu gratinato con pane e pomodori",
     [
       "Tampona e affetta il tofu, ungilo e premilo nel pangrattato. Cuoci in forno già caldo a 200 °C fino a doratura su entrambe le facce.",
       "Lava e taglia i pomodori e servili con tofu e pane."
     ]},
    {"olio-crudo", 5, 5, [cold_oil: 6, tomato: 150, legume: 160, bread: 80],
     "Insalata di legumi e pomodoro condita a crudo",
     [
       "Scola e sciacqua i legumi già cotti. Lava i pomodori e tagliali a spicchi.",
       "Mescola e aggiungi il condimento a freddo. Accompagna con il pane."
     ]},
    {"bun-burger", 8, 20, [bun: 85, patty: 110, tomato: 90, ketchup: 15],
     "Burger vegetale con pomodoro e ketchup",
     [
       "Cuoci il burger su entrambi i lati come indicato sulla confezione. Lava il pomodoro e affettalo.",
       "Apri il panino, tosta i lati tagliati e farcisci con burger, pomodoro e ketchup."
     ]},
    {"burger-cipolle-croccanti", 10, 20,
     [bun: 85, patty: 110, tomato: 90, ketchup: 12, crispy_onion: 8],
     "Burger vegetale con pomodoro e cipolle croccanti",
     [
       "Cuoci il burger su entrambi i lati come indicato sulla confezione. Se il pomodoro è fresco lavalo e affettalo, altrimenti scaldalo e scolalo.",
       "Tosta il panino aperto. Farcisci con il burger, il pomodoro, il ketchup e le cipolle fritte croccanti aggiunte alla fine."
     ]},
    {"bun-tofu", 10, 20, [bun: 85, tofu: 130, tomato: 80, mustard: 10, oil: 5],
     "Panino con tofu dorato alla senape",
     [
       "Tampona il tofu, affettalo e rosolalo nell’olio fino a doratura. Lava e taglia il pomodoro.",
       "Tosta il panino aperto, spalma la senape e farcisci con tofu e pomodoro."
     ]},
    {"toast-farcito", 6, 10, [bread: 100, sandwich_slice: 40, tomato: 80, hummus: 50],
     "Pane tostato con fette vegetali e hummus",
     [
       "Tosta il pane e spalma l’hummus. Lava e affetta il pomodoro.",
       "Aggiungi le fette vegetali e il pomodoro."
     ]},
    {"piada-olive", 7, 10, [wrap: 100, hummus: 70, olives: 20, tomato: 90],
     "Piadina con hummus, pomodoro e olive",
     [
       "Sgocciola le olive, elimina i noccioli e pesa la polpa. Lava il pomodoro e riducilo a dadini.",
       "Scalda la piadina su entrambi i lati, spalma l’hummus, aggiungi pomodoro e olive e ripiega."
     ]},
    {"zuppa-disidratata", 8, 35, [dry_soup: 75, bread: 55, oil: 6], "Zuppa con crostini dorati",
     [
       "Pesa la miscela a secco e cuocila nell’acqua indicata sulla confezione per l’intero tempo previsto.",
       "Taglia il pane a dadini e dorali nell’olio in padella. Aggiungili alla zuppa al momento di servire."
     ]},
    {"zuppa-ammollo", 10, 840, [soak_soup: 80, bread: 50, oil: 6],
     "Zuppa rustica con pane tostato",
     [
       "Pesa il misto secco e segui le indicazioni di ammollo della confezione, iniziando la sera prima. Scola e sciacqua.",
       "In acqua nuova porta a pieno bollore, mantienilo per almeno 30 minuti e continua secondo etichetta fino a completa cottura dei legumi. Servi con olio e pane tostato."
     ]},
    {"risotto-pronto", 12, 35, [risotto: 85, legume: 120, oil: 6], "Risotto con legumi mantecati",
     [
       "Pesa il preparato secco, aggiungi l’acqua indicata in etichetta e cuoci mescolando come da confezione.",
       "Scola e sciacqua i legumi già cotti, schiacciane metà e scaldali nel risotto. Manteca con l’olio."
     ]},
    {"crostoni-orto", 12, 40, [fresh_vegetable: 200, bread: 100, legume: 140, oil: 8],
     "Crostoni con crema di legumi e ortaggi in padella",
     [
       "Pesa gli ortaggi al netto degli scarti. Se sono freschi, lavali e tagliali se necessario. Cuocili a fondo con metà olio e poca acqua, seguendo la confezione anche per i surgelati.",
       "Sgocciola e schiaccia i legumi cotti con il resto dell’olio. Tosta il pane e distribuisci sopra crema e ortaggi."
     ]},
    {"ortaggi-legumi", 12, 40, [cook_veg: 160, legume: 160, bread: 90, oil: 8],
     "Padellata di ortaggi e legumi con pane tostato",
     [
       "Pesa gli ortaggi al netto degli scarti. Se sono freschi, lavali e tagliali a pezzetti. Cuocili a fondo con olio e poca acqua seguendo le indicazioni sulla confezione, anche per i surgelati.",
       "Scola e sciacqua i legumi già cotti. Uniscili agli ortaggi e fai insaporire a fuoco basso per qualche minuto. Accompagna con il pane tostato."
     ]},
    {"crespelle", 18, 30, [flour: 75, oil: 8, hummus: 65, tomato: 100],
     "Crespelle salate con hummus e pomodoro",
     [
       "Mescola la farina con circa il doppio del suo peso d’acqua e stempera i grumi. Scalda l’olio in una padella antiaderente.",
       "Versa la pastella in piccoli dischi e cuoci a fondo su entrambi i lati. Farcisci con l’hummus e il pomodoro lavato e tagliato."
     ]},
    {"secondo-reidratato", 12, 45, [patty_mix: 65, tomato: 140, bread: 60, oil: 8],
     "Dischi vegetali con pane e pomodori",
     [
       "Reidrata il preparato con acqua e rispetta il riposo indicato sulla confezione. Prepara piccoli dischi, versando il composto direttamente in padella se liquido.",
       "Cuocili completamente in padella con l’olio secondo etichetta. Servi con il pane e il pomodoro lavato a fette."
     ]},
    {"polenta-rustica", 18, 60, [cornmeal: 75, ready_sauce: 90, legume: 150],
     "Polenta con legumi al sugo",
     [
       "Porta a bollore l’acqua indicata sulla confezione, versa la farina a pioggia e mescola fino a completa cottura.",
       "Sgocciola e sciacqua i legumi cotti. Scaldali nel sugo e versali sulla polenta."
     ]},
    {"polenta-griglia", 10, 18, [grill_polenta: 220, ready_sauce: 90, legume: 150],
     "Polenta grigliata con legumi in umido",
     [
       "Taglia la polenta pronta a fette e dorala sulla piastra su entrambi i lati.",
       "Sgocciola i legumi cotti e scaldali con il sugo. Servili sulla polenta."
     ]},
    {"sfoglia", 15, 50, [pastry_dough: 100, tofu: 110, tomato: 100],
     "Sfogliata di tofu e pomodoro",
     [
       "Sbriciola il tofu. Lava e affetta il pomodoro, eliminando l’acqua in eccesso.",
       "Stendi la pasta su carta forno, copri con tofu e pomodoro e ripiega i bordi. Cuoci in forno preriscaldato per tempo e temperatura indicati sulla confezione, fino a completa cottura della base."
     ]},
    {"pane-infornato", 10, 30, [bake_bread: 120, hummus: 65, tomato: 100, leaves: 35],
     "Panino caldo con hummus e pomodoro",
     [
       "Preriscalda il forno e cuoci il pane per il tempo e alla temperatura indicati sulla confezione. Verifica che sia cotto anche al centro.",
       "Lava e asciuga le foglie e affetta il pomodoro lavato. Lascia intiepidire il pane, aprilo e farciscilo con hummus, pomodoro e insalata."
     ]},
    {"pizza-insalata", 8, 35, [topped_pizza: 210, leaves: 60, tomato: 100, oil: 5],
     "Pizza con insalata di pomodori e foglie verdi",
     [
       "Preriscalda il forno. Segui la confezione per temperatura, tempo e modalità di cottura della pizza. Cuocila finché la base è ben cotta e il centro caldo.",
       "Lava e asciuga le foglie, lava e taglia i pomodori. Condisci l’insalata con l’olio e servila a parte con la porzione di pizza."
     ]},
    {"pizza-orto", 8, 25, [pizza_base: 160, sauce: 85, olives: 20, oil: 5],
     "Pizza veloce con pomodoro e olive",
     [
       "Sgocciola le olive e pesale senza noccioli. Distribuisci il pomodoro sulla base pronta e unisci olio e olive.",
       "Preriscalda il forno e cuoci secondo la confezione fino a doratura."
     ]},
    {"pizza-stesa", 15, 60, [pizza_dough: 190, sauce: 95, olives: 25, oil: 5],
     "Pizza al pomodoro e olive",
     [
       "Stendi la pasta pronta su carta forno rispettando il riposo da confezione. Scola le olive e pesale senza noccioli.",
       "Distribuisci pomodoro, olive e olio. Cuoci fino a completa cottura nel forno già caldo seguendo le istruzioni della base."
     ]},
    {"legumi-concentrato", 8, 18, [legume: 170, tomato_paste: 20, bread: 85, oil: 7],
     "Legumi al concentrato con pane tostato",
     [
       "Sciogli il concentrato in poca acqua calda con l’olio. Unisci i legumi cotti scolati e fai sobbollire per dieci minuti.",
       "Tosta il pane e servilo con la crema di legumi."
     ]},
    {"pasta-ripiena-rossa", 9, 20, [filled_pasta: 150, sauce: 130, oil: 6],
     "Pasta ripiena al pomodoro",
     [
       "Cuoci il pomodoro con l’olio per una decina di minuti. Lessa la pasta ripiena in acqua bollente secondo confezione.",
       "Scola delicatamente e unisci al sugo."
     ]},
    {"pasta-funghi", 15, 75, [pasta: 90, dried_mushrooms: 12, cooking_cream: 50],
     "Pasta cremosa ai funghi",
     [
       "Pesa i funghi secchi, ammollali come da confezione, scola e risciacqua. Cuocili a fondo in padella con acqua pulita per il tempo richiesto.",
       "Lessa la pasta e scolala. Scalda la crema vegetale con i funghi e manteca la pasta."
     ]},
    {"crema-reidratata", 8, 20, [hummus_powder: 45, bread: 90, tomato: 130, oil: 5],
     "Tartine con hummus e pomodori",
     [
       "Pesa la polvere, ricostituisci l’hummus con acqua e olio seguendo dosi e riposo della confezione.",
       "Spalma sul pane tostato e guarnisci con il pomodoro lavato e tagliato."
     ]},
    {"vinaigrette", 8, 10, [vinegar: 8, oil: 8, legume: 160, tomato: 140, bread: 70],
     "Insalata di legumi con vinaigrette",
     [
       "Sbatti aceto e olio con una forchetta. Sgocciola e sciacqua i legumi cotti, lava e taglia il pomodoro.",
       "Unisci, condisci e servi con il pane."
     ]},
    {"capperi-olive", 10, 25, [pasta: 90, capers: 8, olives: 20, sauce: 120],
     "Pasta al sugo di olive e capperi",
     [
       "Sciacqua bene i capperi per dissalarli. Scola e snocciola le olive, pesa la polpa e tritala.",
       "Cuoci il pomodoro con capperi e olive per dieci minuti. Lessa la pasta, scolala e saltala nel sugo."
     ]},
    {"patate-salsa", 10, 45, [oven_potatoes: 230, tofu: 150, dip: 15, oil: 6],
     "Patate al forno con tofu e salsa a parte",
     [
       "Distribuisci le patate su una teglia e cuocile nel forno già caldo secondo la confezione.",
       "Tampona il tofu e rosolalo a cubetti nell’olio. Servi con le patate e la salsa in una ciotolina."
     ]},
    {"tofu-glassato", 12, 25, [tofu: 135, starch: 10, soy_sauce: 10, oil: 7, rice: 75],
     "Tofu croccante con riso e salsa di soia",
     [
       "Lessa il riso secondo confezione. Tampona il tofu e passa i cubetti nell’amido.",
       "Rosolali bene nell’olio. Sfuma con la salsa di soia diluita in poca acqua e servi con il riso scolato."
     ]},
    {"riso-zafferano", 12, 35, [rice: 85, saffron: 0.1, legume: 140, soffritto: 30, oil: 8],
     "Riso allo zafferano con legumi",
     [
       "Sciogli lo zafferano in polvere in poca acqua calda. Trita le verdure del soffritto se intere e falle appassire con l’olio, seguendo la confezione.",
       "Aggiungi il riso pesato a secco e coprilo con acqua calda. Cuoci secondo la confezione, mescolando e aggiungendo altra acqua se occorre.",
       "Scola e sciacqua i legumi già cotti. Uniscili al riso negli ultimi minuti, poi incorpora lo zafferano con la sua acqua e mescola."
     ]},
    {"noodles-secchi", 12, 25, [dry_noodles: 85, tofu: 130, carrot: 100, soy_sauce: 10, oil: 6],
     "Noodles saltati con tofu e carote",
     [
       "Pesa i noodles a secco. Prepara e cuoci in acqua secondo la confezione e scolali.",
       "Lava e taglia le carote a bastoncini. Tampona il tofu e taglialo a dadini. Rosola entrambi con l’olio in una padella larga.",
       "Salta brevemente i noodles con tofu e carote, aggiungendo la salsa di soia e poca acqua."
     ]},
    {"riso-edamame", 12, 30, [cooked_edamame: 110, rice: 80, carrot: 90, tofu: 80, oil: 6],
     "Riso con edamame, carote e tofu",
     [
       "Cuoci gli edamame secondo la confezione fino a completa cottura. Se sono nel baccello, scartalo e pesa solo i semi edibili.",
       "Lessa il riso pesato a secco e scolalo. Lava le carote e tagliale a dadini. Rosolale con il tofu a cubetti nell’olio, aggiungi il riso e gli edamame e salta tutto insieme."
     ]},
    {"insalata-condita", 8, 15, [dressed_salad: 130, tofu: 125, bread: 80],
     "Insalata con tofu alla piastra e crostini",
     [
       "Tampona il tofu, affettalo e cuocilo su una piastra antiaderente ben calda, girandolo a metà cottura. Tosta il pane e taglialo a cubetti.",
       "Prepara l’insalata secondo la confezione. Mescola anche il condimento eventualmente fornito a parte prima di pesare la porzione. Servi con il tofu e i crostini."
     ]},
    {"crostoni-sottolio", 8, 15, [oil_preserve: 30, legume: 160, bread: 90],
     "Crostoni con crema di legumi e sott’oli",
     [
       "Mescola la conserva per distribuire l’olio. Preleva la porzione insieme al suo condimento e taglia i pezzi più grandi.",
       "Scola e sciacqua i legumi già cotti. Schiacciali con poca acqua calda e l’olio della porzione. Tosta il pane, spalma la crema e distribuisci i sott’oli."
     ]},
    {"crostoni-conserva", 8, 15, [drained_preserve: 30, legume: 160, bread: 90, oil: 5],
     "Crostoni con crema di legumi e verdure sgocciolate",
     [
       "Sgocciola bene la conserva prima di pesarla e taglia le verdure a pezzetti.",
       "Scola e sciacqua i legumi già cotti, schiacciali con l’olio e poca acqua calda. Tosta il pane, spalma la crema e distribuisci le verdure."
     ]},
    {"legumi-piccanti", 8, 18, [hot_relish: 4, sauce: 140, legume: 180, bread: 80],
     "Legumi al pomodoro piccante con pane tostato",
     [
       "Mescola il condimento piccante con il suo olio e pesane una piccola dose. Scalda il pomodoro con il condimento.",
       "Sgocciola e sciacqua i legumi cotti. Falli sobbollire nel sugo per dieci minuti e servi con il pane tostato."
     ]},
    {"spezie", 8, 18, [spice: 1, oil: 8, legume: 180, bread: 90], "Legumi speziati su pane caldo",
     [
       "Scola i legumi cotti, sciacquali e scaldali con olio, spezie e un goccio d’acqua. Togli eventuali foglie intere.",
       "Schiacciane una parte e servili sul pane tostato."
     ]},
    {"brodo-rapido", 8, 25, [stock_cube: 3, small_pasta: 60, legume: 150, oil: 5],
     "Minestra di pastina e legumi",
     [
       "Sciogli il preparato per brodo in acqua calda rispettando la diluizione indicata.",
       "Cuoci nel brodo la pastina e aggiungi i legumi cotti e scolati. Completa con olio a crudo."
     ]},
    {"insalata-sale", 6, 8, [tomato: 180, oil: 7, salt: 1, bread: 100, tofu: 120],
     "Pane con pomodoro condito e tofu dorato",
     [
       "Tampona il tofu e rosolalo a cubetti in padella con metà olio.",
       "Lava e taglia il pomodoro, condiscilo con il resto dell’olio e il sale sciolto in poca acqua. Servi sul pane insieme al tofu."
     ]}
  ]

  def all do
    for {id, minutes, total, roles, title, steps} <- @recipes do
      %{
        id: id,
        roles: roles,
        minutes: minutes,
        total: total,
        slots: ~w(lunch dinner),
        mode: if(minutes <= 5 or id == "legumi-agrumi", do: "express", else: "cook"),
        directions: {title, steps}
      }
    end
  end
end
