defmodule Dispensa.DynamicRecipes.Components do
  @moduledoc """
  What a cook knows about each culinary role, independent of any recipe:
  serving, effort, time, how much taste it brings, its cuisine and the
  sentence that prepares it. `Composer` combines these facts.

  * `dose`: grams or millilitres for one person, before adapting the portion.
  * `effort`: 0 assemble or heat, 1 one simple cooking, 2 hands-on cooking.
  * `total`: estimated minutes from the fridge to the table, weighing and
    heating the pan included, rounded up to five for whatever is cooked. A
    litre of water takes about seven to boil. The pack instructions always
    prevail.
  * `times`: the foods of the role that need less, or more, than the others.
    Red lentil pasta boils in five minutes, durum wheat pasta in eleven. The
    first expression found in the name of the food wins, so the slow foods
    come first: rice with quinoa takes the time of the rice.
  * `cut`: sliced before it goes in the pan, so it keeps both hands busy.
  * `taste`: 0 plain, 1 helps, 2 enough to season a dish on its own.
  * `main`: the name of the dish when the food changes form in it.
  * `cuisine`: strong aromatic profiles that are not mixed with another one.
  * `prep`: how to prepare it, `%` is the actual food. A sentence that names one
    food belongs to a role with that food only, or goes in `by_label`.
  """

  @components %{
    # Proteins
    legume: %{dose: 160, prep: "Sgocciola i legumi già cotti (%) e sciacquali."},
    edamame: %{dose: 130, prep: "Sgocciola gli edamame già cotti."},
    lupini: %{
      dose: 90,
      taste: 1,
      prep: "Sciacqua bene i lupini. Se preferisci, elimina la pellicina esterna."
    },
    tofu: %{
      dose: 150,
      effort: 1,
      total: 15,
      cut: true,
      prep:
        "Tampona il %, taglialo a cubetti e doralo in padella antiaderente su tutti i lati, seguendo la confezione."
    },
    smoked_tofu: %{
      dose: 150,
      effort: 1,
      total: 15,
      cut: true,
      taste: 2,
      prep:
        "Tampona il tofu affumicato, taglialo a cubetti e doralo in padella antiaderente, seguendo la confezione."
    },
    herb_tofu: %{
      dose: 150,
      cuisine: :mediterranean,
      effort: 1,
      total: 15,
      cut: true,
      taste: 2,
      prep:
        "Taglia a fette il tofu già insaporito (%) e scaldalo in padella antiaderente, seguendo la confezione."
    },
    tempeh: %{
      dose: 130,
      effort: 1,
      total: 15,
      cut: true,
      taste: 1,
      prep:
        "Taglia il tempeh a fettine e doralo in padella antiaderente sui due lati, seguendo la confezione."
    },
    falafel: %{
      dose: 110,
      cuisine: :middle_eastern,
      effort: 1,
      total: 15,
      taste: 2,
      prep: "Cuoci i falafel in forno o in padella secondo i tempi della confezione."
    },
    soy_burger: %{
      dose: 110,
      effort: 1,
      total: 15,
      taste: 2,
      prep:
        "Cuoci il burger di soia in padella antiaderente secondo la confezione, girandolo a metà cottura."
    },
    microwave_burger: %{
      dose: 200,
      total: 8,
      taste: 2,
      prep: "Togli l’involucro ai burger e cuocili al microonde secondo la confezione."
    },
    patty: %{
      dose: 100,
      effort: 1,
      total: 15,
      taste: 2,
      by_label: %{
        "bastoncini di tofu e carote" =>
          "Cuoci i bastoncini di tofu e carote in padella secondo la confezione, girandoli fino a completa cottura."
      },
      prep:
        "Per il secondo (%) segui i tempi di cottura della confezione, in padella o in forno, girando a metà cottura."
    },
    strips: %{
      dose: 110,
      effort: 1,
      total: 10,
      taste: 2,
      prep: "Rosola gli straccetti vegetali in padella antiaderente secondo la confezione.",
      by_label: %{
        "secondo vegetale a pezzi" =>
          "Taglia il secondo vegetale a pezzetti e cuocilo in padella secondo la confezione, fino a completa cottura.",
        "spezzatino alla pizzaiola" =>
          "Scalda lo spezzatino in padella come indicato sulla confezione.",
        "tofu di legumi" =>
          "Taglia il tofu di legumi a strisce e rosolalo in padella fino a completa cottura secondo le istruzioni della confezione.",
        "seitan" =>
          "Taglia il seitan a strisce e rosolalo in padella seguendo le istruzioni della confezione."
      }
    },
    slices: %{dose: 50, taste: 2, prep: "Separa le fette di affettato vegetale."},
    stewed_legume: %{
      dose: 220,
      total: 8,
      taste: 2,
      saucy: true,
      prep: "Scalda i legumi già conditi (%) in un pentolino, mescolando di tanto in tanto."
    },
    curry: %{
      dose: 215,
      total: 5,
      taste: 2,
      saucy: true,
      cuisine: :indian,
      prep: "Scalda i ceci al curry secondo la confezione."
    },
    textured_protein: %{
      dose: 40,
      effort: 2,
      total: 25,
      prep:
        "Pesa le proteine vegetali a secco. Reidratale in abbondante acqua calda per il tempo indicato sulla confezione. Strizzale bene e rosolale in padella."
    },
    dry_ragu: %{
      dose: 40,
      effort: 2,
      total: 25,
      prep:
        "Cuoci il % in padella con l’acqua indicata sulla confezione, 15–20 minuti a fuoco dolce, mescolando ogni tanto."
    },
    split_lentils: %{
      dose: 75,
      effort: 2,
      total: 20,
      prep:
        "Sciacqua le lenticchie decorticate e lessale in acqua, senza ammollo, finché diventano cremose. Segui i tempi della confezione."
    },
    dry_lentils: %{
      dose: 75,
      effort: 2,
      total: 45,
      prep:
        "Sciacqua le lenticchie secche e lessale in acqua finché sono tenere. Controlla sulla confezione tempi ed eventuale ammollo."
    },
    dry_split_pulses: %{
      dose: 70,
      effort: 2,
      total: 60,
      prep:
        "Pesa i legumi (%) a secco. Controlla in anticipo se la confezione richiede ammollo e segui le istruzioni. Sciacquali e lessali in acqua nuova per tutto il tempo indicato, fino a completa cottura."
    },
    # Allow for soaking overnight and cooking, even for an instant side.
    dry_beans: %{
      dose: 70,
      effort: 2,
      total: 14 * 60,
      prep:
        "La sera prima pesa i legumi (%) a secco e lasciali in ammollo per 12 ore o quanto indicato sulla confezione. Elimina l’acqua, sciacquali e falli bollire in acqua nuova a 100 °C per almeno 30 minuti. Prosegui la cottura per il tempo indicato sulla confezione, finché sono completamente teneri. Scolali."
    },
    chickpea_flour: %{
      dose: 75,
      main: "frittata di ceci",
      effort: 2,
      total: 45,
      taste: 1,
      prep:
        "Stempera la farina di ceci con circa tre volte il suo peso di acqua, mescolando con una frusta per evitare i grumi. Lascia riposare la pastella almeno 20 minuti."
    },

    # Starches
    bread: %{dose: 100, prep: "Affetta il pane e, se vuoi, tostalo."},
    pan_bread: %{
      dose: 70,
      effort: 2,
      total: 35,
      prep:
        "Pesa la farina e impastala con acqua, circa 60 ml ogni 100 g di farina. Fai riposare 15 minuti, stendi dischi sottili e cuocili in padella antiaderente calda su entrambi i lati finché sono cotti anche al centro."
    },
    frisella: %{
      dose: 90,
      total: 5,
      cuisine: :mediterranean,
      prep: "Bagna rapidamente le friselle sotto l’acqua e lasciale ammorbidire qualche minuto."
    },
    flatbread: %{
      dose: 120,
      total: 12,
      times: [{~r/carasau/u, 3}],
      by_label: %{"pane carasau" => "Spezza il pane carasau e servilo croccante."},
      cuisine: :mediterranean,
      prep: "Scalda la base (%) in forno secondo la confezione."
    },
    wrap: %{dose: 100, total: 3, prep: "Scalda la piadina in padella pochi secondi per lato."},
    grain: %{
      dose: 200,
      total: 4,
      prep: "Sgrana il cereale già cotto (%) e, se la confezione lo richiede, scaldalo.",
      by_label: %{
        "quinoa sgocciolata" => "Scola la quinoa dal liquido di governo, pesala e sgranala."
      }
    },
    farro: %{dose: 200, prep: "Sgrana il farro già cotto con una forchetta."},
    warm_rice: %{
      dose: 200,
      total: 4,
      prep: "Scalda il riso già precotto secondo la confezione e sgranalo."
    },
    warm_grain: %{
      dose: 200,
      total: 5,
      prep: "Scalda il cereale già cotto (%) secondo la confezione e sgranalo."
    },
    curry_rice: %{
      dose: 200,
      total: 5,
      taste: 2,
      cuisine: :indian,
      prep: "Scalda il riso al curry secondo la confezione e sgranalo."
    },
    quinoa_mix: %{dose: 200, prep: "Sgrana la quinoa già pronta con una forchetta."},
    warm_potatoes: %{
      dose: 220,
      total: 10,
      taste: 1,
      prep: "Scalda le patate già cotte secondo la confezione."
    },
    mash: %{
      dose: 80,
      effort: 1,
      total: 15,
      taste: 1,
      prep:
        "Pesa il preparato per purè a secco, aggiungi l’acqua indicata sulla confezione e cuocilo mescolando per il tempo richiesto."
    },
    oven_potatoes: %{
      cut: true,
      dose: 220,
      effort: 1,
      total: 35,
      prep:
        "Se fresche, lava, sbuccia e taglia le patate a spicchi. Distribuiscile sulla teglia senza scongelarle se surgelate. Cuocile a fondo in forno seguendo la confezione, girandole a metà cottura.",
      by_label: %{
        "patate rustiche al rosmarino" =>
          "Cuoci le patate rustiche ancora surgelate in padella seguendo le indicazioni della confezione.",
        "patate grigliate al rosmarino" =>
          "Porta le patate grigliate al rosmarino ancora surgelate a completa cottura seguendo le indicazioni della confezione."
      }
    },
    potatoes: %{
      dose: 300,
      effort: 2,
      total: 40,
      cut: true,
      prep:
        "Lava le patate, tagliale a pezzi regolari e lessale o cuocile in forno finché sono tenere.",
      by_label: %{
        "patate dolci" =>
          "Lava e sbuccia le patate dolci, tagliale a cubetti regolari e lessale o cuocile in forno finché sono tenere."
      }
    },
    rice: %{
      dose: 85,
      effort: 1,
      total: 20,
      prep: "Pesa il riso a secco e lessalo secondo la confezione."
    },
    dry_grain: %{
      dose: 75,
      effort: 1,
      total: 30,
      times: [
        {~r/precott/u, 20},
        {~r/orzo perlato/u, 40},
        {~r/farro|orzo|miglio|avena|segale/u, 30},
        {~r/\briso\b/u, 25},
        {~r/quinoa|bulgur/u, 20}
      ],
      by_label: %{
        "bulgur ai carciofi" =>
          "Versa la miscela di bulgur e carciofi in pentola, aggiungi l’acqua nelle proporzioni indicate sulla confezione e cuoci fino ad assorbimento. Sgrana con una forchetta.",
        "quinoa alle verdure" =>
          "Versa la miscela di quinoa e verdure in pentola, aggiungi l’acqua e cuoci secondo la confezione. Sgrana quando il liquido è assorbito."
      },
      prep:
        "Pesa il cereale a secco (%). Verifica l’eventuale ammollo, sciacqualo e lessalo in acqua secondo i tempi della confezione. Scolalo e sgranalo."
    },
    slow_grain: %{
      dose: 75,
      effort: 1,
      total: 50,
      prep:
        "Pesa il cereale a secco (%). Controlla in anticipo se serve ammollo, sciacqualo e lessalo per il tempo indicato sulla confezione."
    },
    couscous: %{
      dose: 75,
      effort: 1,
      total: 12,
      prep:
        "Pesa il cous cous a secco. Coprilo con acqua bollente nelle dosi della confezione e sgranalo."
    },
    pasta: %{
      dose: 90,
      effort: 1,
      total: 20,
      times: [
        {~r/semola|\b(grano|farro|mais|riso)\b/u, 20},
        {~r/\b(ceci|lenticchi\w*|pisell\w*|fagiol\w*|fave|legum\w*)\b/u, 15}
      ],
      prep:
        "Pesa la pasta a secco e lessala secondo la confezione. Tieni da parte un po’ di acqua di cottura."
    },
    fresh_pasta: %{
      dose: 110,
      effort: 1,
      total: 15,
      prep:
        "Pesa la pasta (%) come si presenta nella confezione. Lessala in acqua bollente per il tempo indicato e scolala."
    },
    small_pasta: %{
      dose: 50,
      effort: 1,
      total: 15,
      prep:
        "Pesa la pastina a secco e cuocila secondo la confezione direttamente nella zuppa, con acqua se serve."
    },
    filled_pasta: %{
      dose: 125,
      effort: 1,
      total: 15,
      taste: 1,
      cuisine: :mediterranean,
      prep:
        "Lessa la pasta ripiena (%) per i minuti indicati sulla confezione e scolala delicatamente."
    },
    gnocchi: %{
      dose: 220,
      effort: 1,
      total: 15,
      cuisine: :mediterranean,
      prep:
        "Cuoci gli gnocchi in acqua bollente per tutto il tempo indicato sulla confezione e scolali."
    },
    polenta: %{
      dose: 75,
      effort: 2,
      total: 50,
      times: [{~r/istantane|rapid|precott|pochi minuti/u, 15}],
      cuisine: :mediterranean,
      prep:
        "Porta a bollore l’acqua indicata sulla confezione, versa la farina per polenta a pioggia e cuoci mescolando per il tempo indicato."
    },
    grill_polenta: %{
      dose: 160,
      effort: 1,
      total: 10,
      cut: true,
      cuisine: :mediterranean,
      prep:
        "Taglia la polenta pronta a fette e dorala in padella antiaderente o in friggitrice ad aria per circa 10 minuti, girandola a metà."
    },

    # Vegetables
    green_beans: %{dose: 150, prep: "Sgocciola i fagiolini già cotti."},
    tomato: %{dose: 120, taste: 1, prep: "Lava i pomodori e tagliali a metà."},
    leaves: %{dose: 50, prep: "Prepara un letto di foglie di %, già lavate."},
    salad: %{
      dose: 70,
      prep: "Lava le foglie di %, se la confezione lo richiede, e asciugale."
    },
    carrot: %{
      dose: 90,
      total: 10,
      cut: true,
      prep:
        "Se le carote sono intere, lavale, spuntale e tagliale a nastri o a bastoncini. Per quelle già tagliate segui le indicazioni sulla confezione."
    },
    vegetable: %{
      dose: 150,
      total: 5,
      times: [{~r/\bcarote\b/u, 10}],
      prep: "Scalda la verdura (%) in padella con poca acqua, seguendo la confezione.",
      by_label: %{
        "broccoli" => "Dividi i broccoli già cotti in cimette e scaldali con poca acqua.",
        "carote" =>
          "Lava e spunta le carote, tagliale a nastri con un pelapatate e saltale in padella con poca acqua per qualche minuto: devono restare croccanti."
      }
    },
    fresh_vegetable: %{
      dose: 180,
      effort: 1,
      total: 20,
      cut: true,
      times: [
        {~r/barbabietole crude/u, 50},
        {~r/carciofi freschi/u, 30},
        {~r/sedano rapa/u, 25},
        {~r/melanzan|peperon|carot|cavol|fagiolini|\b(zucca|verza|cime|finocchi\w*)\b/u, 20},
        {~r/\b(zucchin\w*|funghi|champignon|asparagi|biet\w*|porri|broccoli)\b/u, 15},
        {~r/spinaci|germogli/u, 10},
        {~r/barbabietol/u, 30}
      ],
      prep:
        "Se la verdura (%) è fresca, lavala, puliscila e tagliala se serve. Cuocila in padella con poca acqua. Se è surgelata, segui le istruzioni della confezione fino a completa cottura.",
      by_label: %{
        "barbabietole" =>
          "Se crude, pela le barbabietole, tagliale a dadini e cuocile finché tenere. Se già cotte, tagliale e scaldale brevemente.",
        "topinambur" =>
          "Spazzola e lava il topinambur. Elimina le parti dure, affettalo sottile e cuocilo coperto in padella con poca acqua finché è tenero.",
        "germogli" =>
          "Scola i germogli se conservati in liquido, oppure sciacquali se freschi. Saltali in padella fino a completa cottura.",
        "barbabietole crude" =>
          "Lava le barbabietole senza tagliarle e lessale finché una lama entra senza sforzo, circa 40 minuti. Falle intiepidire, sbucciale e tagliale a spicchi.",
        "carciofi freschi" =>
          "Elimina le foglie esterne, le punte e la barba interna dei carciofi. Tagliali a spicchi e cuocili in padella coperta con poca acqua finché sono teneri.",
        "sedano rapa" =>
          "Sbuccia il sedano rapa, taglialo a cubetti e cuocilo in padella coperta con poca acqua finché è tenero."
      }
    },
    # Washing and slicing a whole head of cabbage is work, unlike a block of tofu.
    raw_vegetable: %{
      dose: 130,
      total: 10,
      cut: true,
      times: [{~r/cappuccio|verza/u, 15}, {~r/cetriol|sedano|ravanell/u, 6}],
      prep: "Lava e affetta sottile la verdura (%), poi condiscila poco prima di servire."
    },
    ready_vegetable: %{
      dose: 150,
      total: 6,
      prep: "Se serve, sgocciola la verdura già cotta (%). Scaldala secondo la confezione."
    },
    seasoned_vegetable: %{
      dose: 100,
      taste: 2,
      total: 3,
      cuisine: :mediterranean,
      prep:
        "Sgocciola le verdure (%) e pesale senza il liquido di governo. Se sono già condite, elimina il condimento in eccesso."
    },
    vegetable_stew: %{
      dose: 180,
      taste: 2,
      total: 8,
      saucy: true,
      cuisine: :mediterranean,
      prep: "Scalda la % in un pentolino, mescolando."
    },
    artichokes: %{
      dose: 110,
      taste: 2,
      cuisine: :mediterranean,
      prep: "Scola i carciofi grigliati e tagliali a spicchi."
    },
    pickled: %{dose: 70, taste: 2, prep: "Sgocciola la verdura conservata (%)."},
    corn: %{dose: 90, prep: "Sgocciola il mais."},
    frozen_vegetable: %{
      dose: 180,
      effort: 1,
      total: 15,
      times: [{~r/fagiolini/u, 20}],
      by_label: %{
        "verdure miste grigliate" =>
          "Cuoci il contorno ancora surgelato in padella, mescolando fino a completa cottura secondo la confezione."
      },
      prep:
        "Versa la verdura ancora surgelata (%) in padella con poca acqua e cuocila completamente secondo la confezione."
    },
    breaded_vegetable: %{
      dose: 110,
      effort: 2,
      total: 25,
      prep:
        "Cuoci le verdure panate (%) ancora surgelate seguendo le istruzioni della confezione, in forno, friggitrice o padella, fino a doratura."
    },
    frozen_spinach: %{
      dose: 180,
      effort: 1,
      total: 15,
      prep:
        "Cuoci gli spinaci ancora surgelati in padella secondo la confezione e falli asciugare."
    },
    frozen_mushrooms: %{
      dose: 160,
      effort: 1,
      total: 15,
      prep:
        "Versa i funghi ancora surgelati in padella e cuocili completamente secondo la confezione, finché l’acqua è evaporata."
    },
    seasoned_mushrooms: %{
      dose: 160,
      effort: 1,
      total: 15,
      taste: 2,
      cuisine: :mediterranean,
      prep:
        "Versa i funghi già conditi ancora surgelati in padella e cuocili completamente secondo la confezione.",
      by_label: %{
        "funghi trifolati" =>
          "Sgocciola i funghi trifolati dal condimento in eccesso e scaldali in padella."
      }
    },

    # Soups and ready meals
    gazpacho: %{
      dose: 150,
      total: 2,
      taste: 2,
      prep: "Tieni il gazpacho in frigorifero. Mescolalo e versalo freddo in una ciotola."
    },
    ready_soup: %{
      dose: 330,
      total: 10,
      taste: 2,
      by_label: %{
        "minestrone senza patate" =>
          "Versa il minestrone senza patate in pentola, portalo a ebollizione e fallo bollire per almeno 3 minuti, mescolando."
      },
      prep: "Scalda la zuppa pronta (%) secondo la confezione, mescolando."
    },
    soup: %{
      dose: 330,
      total: 10,
      taste: 2,
      prep: "Scalda la zuppa pronta (%) secondo la confezione, mescolando."
    },
    soup_mix: %{
      dose: 300,
      effort: 1,
      total: 30,
      taste: 2,
      prep:
        "Versa la zuppa ancora da cuocere (%) in pentola, aggiungi acqua se indicato sulla confezione e cuocila per il tempo richiesto."
    },
    oven_meal: %{
      dose: 180,
      effort: 2,
      total: 25,
      prep:
        "Cuoci o scalda il piatto (%) ancora surgelato seguendo le indicazioni della confezione, finché ben caldo."
    },
    spring_rolls: %{
      dose: 180,
      effort: 2,
      total: 25,
      cuisine: :asian,
      prep:
        "Cuoci gli involtini primavera ancora surgelati come indicato sulla confezione, fino a doratura.",
      by_label: %{
        "involtini freschi da scaldare" =>
          "Cuoci gli involtini freschi in forno o friggitrice ad aria secondo la confezione, fino a completa cottura."
      }
    },
    ready_meal: %{
      dose: 220,
      total: 4,
      taste: 2,
      prep: "Apri il piatto pronto (%). Mescolalo e, se la confezione lo prevede, scaldalo.",
      by_label: %{
        "lasagne al ragù vegetale" =>
          "Scalda le lasagne al microonde seguendo le istruzioni della confezione, lasciale riposare e servi.",
        "noodles precotti con salsa" =>
          "Separa i noodles nella busta chiusa. Scaldali nel wok con poca acqua e il condimento incluso secondo la confezione."
      }
    },
    sandwich: %{
      dose: 150,
      total: 2,
      taste: 2,
      prep:
        "Tieni i tramezzini in frigorifero fino al pasto. Apri la confezione e servili freddi."
    },
    # Allow for heating the water before the 3–5 minutes on the Mulan pack.
    steamed_dumplings: %{
      dose: 150,
      effort: 1,
      total: 10,
      taste: 2,
      cuisine: :asian,
      prep:
        "Scalda i ravioli di verdure a bagnomaria per 3–5 minuti seguendo le istruzioni della confezione da 150 g. Servili ben caldi.",
      times: [{~r/gyoza/u, 20}],
      by_label: %{
        "gyoza di verdure" =>
          "Cuoci i gyoza ancora surgelati secondo la confezione, in padella o a vapore, finché ben caldi. Servi anche la quota della salsa inclusa, se presente."
      }
    },

    # Seasonings
    avocado: %{
      dose: 60,
      cut: true,
      taste: 1,
      prep: "Lava l’avocado, aprilo e togli il nocciolo. Pesa la polpa e tagliala a cubetti."
    },
    grated: %{
      dose: 8,
      taste: 2,
      prep: "Distribuisci il grattugiato vegetale sul piatto al momento di servire."
    },
    hummus: %{
      dose: 55,
      taste: 2,
      prep: "Ammorbidisci l’hummus con poca acqua e aggiungilo a cucchiaiate."
    },
    hummus_powder: %{
      dose: 30,
      taste: 2,
      total: 5,
      prep:
        "Mescola l’hummus in polvere con l’acqua indicata sulla confezione fino a ottenere una crema."
    },
    pesto: %{
      dose: 25,
      taste: 2,
      cuisine: :mediterranean,
      prep: "Stempera il % con poca acqua tiepida e aggiungilo fuori dal fuoco."
    },
    savory_spread: %{
      dose: 25,
      taste: 2,
      prep: "Ammorbidisci la % con poca acqua e usala come condimento.",
      by_label: %{
        "guacamole" => "Aggiungi il guacamole a cucchiaiate.",
        "legumi e ortaggi sott’olio" =>
          "Mescola i legumi e gli ortaggi con il condimento della confezione e distribuiscili sul piatto.",
        "funghi conservati sott’olio" =>
          "Distribuisci i funghi conservati e parte del loro olio come condimento.",
        "olive sott’olio" =>
          "Distribuisci le olive denocciolate e parte del loro olio come condimento.",
        "formaggio vegetale a cubetti" =>
          "Taglia a cubetti il formaggio vegetale e distribuiscilo sul piatto."
      }
    },
    tahini: %{
      dose: 18,
      taste: 1,
      prep: "Diluisci la % con poca acqua fino a ottenere una salsa liscia."
    },
    ready_sauce: %{
      dose: 100,
      taste: 2,
      total: 5,
      cuisine: :mediterranean,
      prep: "Scalda il condimento pronto (%) in un pentolino."
    },
    rich_sauce: %{
      dose: 45,
      taste: 2,
      total: 5,
      cuisine: :mediterranean,
      prep: "Scalda il % a fuoco dolce.",
      by_label: %{
        "verdure conservate sgocciolate" =>
          "Sgocciola le verdure conservate, pesa la parte sgocciolata e scaldale brevemente se le servi con una base calda.",
        "caponata" => "Servi la caponata pronta a temperatura ambiente o leggermente scaldata."
      }
    },
    sauce: %{
      dose: 130,
      taste: 1,
      effort: 1,
      total: 15,
      cuisine: :mediterranean,
      prep: "Fai restringere il pomodoro in padella per una decina di minuti."
    },
    tomato_paste: %{
      dose: 25,
      taste: 1,
      total: 5,
      cuisine: :mediterranean,
      prep: "Sciogli il concentrato di pomodoro in poca acqua calda e scaldalo qualche minuto."
    },
    soy_sauce: %{dose: 10, taste: 2, cuisine: :asian, prep: "Condisci con un filo di %."},
    lemon: %{dose: 10, taste: 1, prep: "Completa con il succo di limone."},
    soffritto: %{
      dose: 35,
      by_label: %{
        "pasta aromatica" =>
          "Sciogli la pasta aromatica in padella con poca acqua e falla appassire a fuoco dolce prima di unire gli altri ingredienti."
      },
      taste: 1,
      effort: 1,
      total: 12,
      cut: true,
      cuisine: :mediterranean,
      prep:
        "Taglia finemente gli ortaggi del soffritto se interi. Falli appassire in padella con poca acqua, aggiungendone altra se serve. Cuoci fino a renderli teneri, rispettando le istruzioni della confezione anche se surgelati. Uniscili alla base calda."
    },
    oil: %{dose: 8, taste: 1, prep: "Condisci con l’olio."},
    yeast: %{dose: 8, taste: 1, prep: "Cospargi con il lievito alimentare in scaglie."},
    olives: %{
      dose: 25,
      taste: 2,
      cuisine: :mediterranean,
      prep: "Sgocciola le olive, elimina eventuali noccioli e pesa la polpa prima di affettarla."
    },
    mayo: %{dose: 15, taste: 2, prep: "Accompagna con la maionese vegetale."},
    sundried_tomato: %{
      dose: 25,
      taste: 2,
      cuisine: :mediterranean,
      prep:
        "Se necessario ammorbidisci i pomodori secchi come indicato in etichetta, scolali e tagliali a striscioline.",
      by_label: %{
        "pomodori secchi sott’olio" =>
          "Taglia a striscioline i pomodori conservati e distribuiscili sul piatto con parte del loro olio.",
        "pomodori secchi sgocciolati" =>
          "Sgocciola i pomodori conservati, pesali e tagliali a striscioline."
      }
    },
    capers: %{dose: 8, taste: 2, prep: "Sciacqua o sgocciola i capperi e aggiungili."},
    mustard: %{dose: 10, taste: 2, prep: "Accompagna con la senape."},
    ketchup: %{dose: 15, taste: 2, prep: "Accompagna con il ketchup."},
    vinegar: %{dose: 8, taste: 1, prep: "Aggiungi un goccio di %."},
    cooking_cream: %{
      dose: 60,
      taste: 1,
      cuisine: :mediterranean,
      prep: "Scalda la crema da cucina vegetale a fuoco dolce senza farla bollire."
    },
    dried_mushrooms: %{
      dose: 10,
      taste: 2,
      effort: 1,
      total: 25,
      cuisine: :mediterranean,
      prep:
        "Ammolla i porcini secchi in acqua tiepida per il tempo della confezione, strizzali e saltali in padella con un po’ della loro acqua filtrata."
    },
    salsa: %{dose: 50, taste: 2, cuisine: :mexican, prep: "Aggiungi la salsa messicana."},
    savory_nuts: %{dose: 25, taste: 1, prep: "Trita grossolanamente la frutta secca salata."},
    savory_seeds: %{dose: 12, taste: 1, prep: "Completa con i semi salati."},

    # Breakfast and snack bases
    yogurt: %{dose: 200, prep: "Versa la base (%) in una ciotola."},
    coffee_yogurt: %{dose: 200, prep: "Versa la base (%) in una ciotola."},
    plant_dessert: %{dose: 120, prep: "Versa il % in una ciotolina."},
    ice_cream: %{dose: 90, prep: "Servi una porzione di %."},
    pastry: %{dose: 50, prep: "Servi una porzione di %."},
    candy: %{dose: 10, prep: "Tieni da parte le caramelle."},
    shake: %{dose: 30, prep: "Sciogli la polvere (%) in una bevanda fredda e agita bene."},
    drink: %{
      dose: 200,
      prefix: "bevanda di ",
      prep: "Prepara un bicchiere di bevanda di %, fredda o tiepida."
    },
    choc_drink: %{dose: 200, prep: "Prepara un bicchiere di %, fredda o tiepida."},
    orange_juice: %{dose: 180, prep: "Versa la bevanda (%) in un bicchiere."},
    fruit_juice: %{dose: 150, prep: "Versa il % in un bicchiere."},
    chestnuts: %{dose: 60, prep: "Prepara le castagne seguendo le indicazioni sulla confezione."},
    sweet_bread: %{dose: 75, prep: "Affetta il pane e, se vuoi, tostalo."},
    rusks: %{dose: 40, prep: "Disponi le fette biscottate su un piatto."},
    cakes: %{dose: 35, prep: "Disponi le gallette su un piatto senza sovrapporle."},
    choc_cakes: %{dose: 30, prep: "Disponi le gallette al cioccolato su un piatto."},
    cookies: %{dose: 40, prep: "Pesa i biscotti e spezzali a piacere."},
    biscuit: %{dose: 30, prep: "Pesa i biscotti speziati e spezzali a piacere."},
    puffed: %{
      dose: 30,
      prep: "Aggiungi i cereali (%) solo al momento di servire, così restano croccanti."
    },
    crispies: %{dose: 25, prep: "Aggiungi i crispies di soia solo al momento di servire."},
    cereal: %{dose: 50, prep: "Aggiungi i cereali (%) solo al momento di servire."},
    porridge_mix: %{
      dose: 60,
      main: "porridge",
      effort: 1,
      total: 10,
      prep:
        "Pesa il preparato per porridge e cuocilo mescolando con il liquido, secondo la confezione."
    },
    oats: %{
      dose: 55,
      main: "porridge di avena",
      effort: 1,
      total: 10,
      prep:
        "Pesa i fiocchi di avena e cuocili a fuoco dolce con acqua o con la bevanda, mescolando finché sono morbidi."
    },
    flakes: %{
      dose: 50,
      main: "porridge di %",
      effort: 1,
      total: 12,
      prep: "Pesa i %. Cuocili a fuoco dolce nel liquido, mescolando finché sono morbidi."
    },
    protein_powder: %{
      dose: 25,
      main: "frullato con %",
      prep: "Sciogli le proteine in polvere poco alla volta, mescolando per evitare i grumi."
    },
    bar: %{dose: 50, prep: "Taglia la barretta a pezzetti."},
    fruit: %{
      dose: 120,
      prep: "Prepara la frutta (%): lavala o sbucciala e tagliala a pezzi.",
      by_label: %{
        "macedonia fresca" => "Mescola la frutta già tagliata e servi la porzione indicata.",
        "frutta sgocciolata" => "Sgocciola la frutta e pesa la parte edibile.",
        "melagrana" => "Taglia a metà la melagrana e sgranala, senza la pellicina bianca."
      }
    },
    fresh_fruit: %{
      dose: 130,
      prep: "Prepara la frutta (%): lavala o sbucciala e tagliala a pezzi."
    },
    puree: %{dose: 100, prep: "Mescola la % e versala in una ciotola."},
    dried_fruit: %{dose: 25, prep: "Taglia a pezzetti la frutta essiccata (%)."},
    dates: %{
      dose: 30,
      prep: "Controlla che i datteri siano senza nocciolo e tagliali a pezzetti."
    },
    crunchy_fruit: %{dose: 12, prep: "Completa con la frutta liofilizzata o soffiata (%)."},
    fruit_powder: %{dose: 8, prep: "Mescola la frutta in polvere (%) alla base."},
    trail_mix: %{dose: 25, prep: "Pesa il mix (%)."},
    nuts: %{dose: 18, prep: "Trita grossolanamente le %."},
    cashews: %{dose: 18, prep: "Trita grossolanamente gli anacardi."},
    pistachios: %{dose: 18, prep: "Trita grossolanamente i pistacchi."},
    seeds: %{dose: 12, prep: "Cospargi con i semi (%)."},
    compote: %{dose: 25, prep: "Aggiungi la % a cucchiaini."},
    jam: %{dose: 25, prep: "Aggiungi la % a cucchiaini."},
    nut_spread: %{dose: 20, prep: "Mescola la % fino a renderla omogenea e distribuiscila."},
    peanut: %{
      dose: 20,
      prep: "Mescola la crema di arachidi fino a renderla omogenea e distribuiscila."
    },
    sweet_spread: %{dose: 20, prep: "Distribuisci la % in uno strato sottile."},
    chocolate: %{dose: 12, prep: "Riduci il cioccolato fondente in scaglie."},
    cocoa: %{dose: 5, prep: "Setaccia il cacao amaro e mescolalo alla base."},

    # Savoury snacks
    crackers: %{dose: 35, prep: "Disponi la base croccante (%) su un piatto."},
    chips: %{dose: 30, prep: "Pesa le sfogliatine di legumi."}
  }
  @defaults %{effort: 0, total: 3, taste: 0, cuisine: nil, saucy: false, cut: false, prefix: ""}

  def fetch!(role), do: Map.merge(@defaults, Map.fetch!(@components, role))
  def roles, do: Map.keys(@components)

  @doc "Estimated minutes for one food of the role, from its name."
  def minutes(role, name) do
    component = fetch!(role)

    Enum.find_value(component[:times] || [], component.total, fn {words, minutes} ->
      if String.downcase(name) =~ words, do: minutes
    end)
  end

  @doc """
  The minutes of a whole plate, from the `minutes` and `cut` of its pieces. The
  pans work together, so the slowest piece decides. The knife works on one
  piece at a time: with two to slice, such as tempeh and fresh mushrooms, the
  second is ready five minutes later.
  """
  def together(pieces) do
    longest = pieces |> Enum.map(& &1.minutes) |> Enum.max(fn -> 5 end)

    case Enum.sort(for %{cut: true, minutes: minutes} <- pieces, do: -minutes) do
      [_, second | _] -> max(longest, 5 - second)
      _ -> longest
    end
  end

  # Little work for the hands: food that goes to the pan, the pot, the oven or
  # the microwave as it is, or after slicing one block, such as tofu and tempeh.
  # Fresh vegetables to clean and what has to be stirred all the time are cooking.
  @easy ~w(grill_polenta tofu smoked_tofu herb_tofu tempeh falafel soy_burger microwave_burger patty
           strips stewed_legume curry flatbread wrap grain warm_rice warm_grain curry_rice
           warm_potatoes couscous pasta fresh_pasta filled_pasta gnocchi rice dry_grain
           ready_vegetable vegetable_stew frozen_vegetable frozen_spinach frozen_mushrooms
           seasoned_mushrooms ready_soup soup ready_meal steamed_dumplings ready_sauce
           rich_sauce tomato_paste)a
  # On the table within the first number, it counts the second: legume pasta suits
  # a meal of five minutes, durum wheat pasta one of fifteen, farro neither.
  @easy_minutes [{15, 5}, {20, 15}]
  @wait 20

  @doc "Whether this food takes little work and is on the table soon enough."
  def easy?(role, minutes), do: role in @easy and minutes <= @wait

  @doc """
  The minutes of a plate that count against the time of the meal. A dish that
  almost cooks itself counts less than the clock says. With three
  things to follow on the stove at once it is cooking again.
  """
  def hands(pieces) do
    if Enum.count(pieces, &(&1.easy and &1.effort > 0)) > 2 do
      together(pieces)
    else
      # With vegetables to clean the knife is busy: the block of tofu waits.
      knife = Enum.any?(pieces, &(&1.cut and not &1.easy))

      pieces
      |> Enum.map(fn
        %{easy: true, cut: cut} = piece when not (cut and knife) ->
          %{minutes: easy_minutes(piece.minutes), cut: false}

        piece ->
          piece
      end)
      |> together()
    end
  end

  defp easy_minutes(minutes) do
    {_, counted} = Enum.find(@easy_minutes, fn {wait, _} -> minutes <= wait end)
    min(minutes, counted)
  end

  @doc "The minutes of the quickest food of the role."
  def least(role) do
    component = fetch!(role)
    Enum.min([component.total | for({_, minutes} <- component[:times] || [], do: minutes)])
  end

  @doc "The preparation sentence, naming the actual food."
  def prep(role, label) do
    component = fetch!(role)
    String.replace(component[:by_label][label] || component.prep, "%", label)
  end

  @doc "How the food appears in a title."
  def title(role, label), do: fetch!(role).prefix <> label

  @doc "The name of a dish built around this food."
  def main_title(role, label) do
    case fetch!(role) do
      %{main: main} -> String.replace(main, "%", label)
      _ -> title(role, label)
    end
  end
end
