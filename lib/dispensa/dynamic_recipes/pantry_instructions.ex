defmodule Dispensa.DynamicRecipes.PantryInstructions do
  @moduledoc """
  Compose directions from the roles actually used. Water is the only
  untracked ingredient. The complete weekly versions live in Templates.
  """
  def build("pane-pomodoro", p) do
    dish(["Insalata di #{p.bread} e pomodorini", p[:pesto], p[:olives], p[:leaves]], [
      "Lava i pomodorini e tagliali in quarti sopra una ciotola. Schiacciane qualcuno per raccoglierne il succo.",
      p[:oil] && "Versa l’olio nel succo e sbatti con una forchetta.",
      p[:pesto] && "Stempera il pesto nel succo dei pomodorini.",
      "Spezza il pane a bocconi, aggiungilo nella ciotola e mescola. Se è molto asciutto bagnalo con qualche goccia di acqua.",
      p[:olives] && "Taglia a rondelle le olive denocciolate e uniscile al pane.",
      "Lascia insaporire per cinque minuti, finché il pane assorbe il condimento.",
      p[:leaves] && "Incorpora l’insalata già lavata solo al momento di servire."
    ])
  end

  def build("gnocchi", p) do
    sauce = p[:sauce] || p[:tomato] || p[:pesto] || p[:ready_sauce]

    dish(["Gnocchi di patate con #{sauce}", p[:yeast]], [
      "Porta a bollore una pentola di acqua. Prepara prima il condimento, perché gli gnocchi cuociono rapidamente.",
      p[:sauce] &&
        "Fai sobbollire il pomodoro in una padella larga fino a restringerlo leggermente.",
      p[:tomato] &&
        "Lava e taglia i pomodorini, falli ammorbidire in padella con poca acqua e schiacciali per ottenere un fondo cremoso.",
      p[:ready_sauce] && "Scalda il sugo pronto secondo le indicazioni della confezione.",
      p[:pesto] && "Metti il pesto in una ciotola e stemperalo con poca acqua calda.",
      "Immergi gli gnocchi freschi nell’acqua bollente e cuocili seguendo la confezione. Raccoglili delicatamente con una schiumarola.",
      if(p[:pesto],
        do: "Condiscili con il pesto fuori dal fuoco.",
        else: "Trasferiscili nel sugo e mescola delicatamente."
      ),
      p[:yeast] && "Completa con il lievito alimentare in scaglie."
    ])
  end

  def build("bowl-kimchi", p) do
    dish(
      [
        "Bowl di #{p[:warm_rice] || p[:grain]} con kimchi vegano",
        p[:edamame],
        p[:carrot],
        p[:powder]
      ],
      [
        p[:warm_rice] && "Scalda il riso precotto secondo le istruzioni della confezione.",
        "Sgrana i chicchi già cotti e distribuiscili nella ciotola.",
        p[:edamame] && "Sgocciola gli edamame già pronti e disponili su un lato.",
        p[:carrot] && "Lava e spunta le carote. Ricava dei nastri sottili e adagiali sui chicchi.",
        "Scola leggermente il kimchi vegano, taglialo a bocconi e uniscilo alla bowl.",
        p[:powder] &&
          "Lavora le arachidi in polvere con acqua, un cucchiaino alla volta. Distribuisci la crema a filo sul piatto."
      ]
    )
  end

  def build("insalata-patate", p) do
    dish(
      [
        "Insalata tiepida di #{p.warm_potatoes}",
        p[:legume] || p[:edamame],
        p[:green_beans] || p[:tomato],
        p[:lemon] || p[:tahini]
      ],
      [
        "Scalda le patate già cotte secondo le indicazioni della confezione. Dividi i pezzi più grandi.",
        "Sgocciola i legumi già cotti. Schiacciane un cucchiaio con un po’ di acqua calda per legare l’insalata.",
        p[:lemon] && "Mescola il succo di limone alla crema di legumi.",
        p[:tahini] && "Stempera la tahina nella crema di legumi e diluisci con poca acqua.",
        p[:green_beans] && "Sgocciola i fagiolini già cotti e tagliali a metà.",
        p[:tomato] && "Lava i pomodorini e tagliali in quarti.",
        "Mescola le patate tiepide alla crema, incorpora gli altri ingredienti e servi."
      ]
    )
  end

  def build("datteri-ripieni", p) do
    cream = p[:nut_spread] || p[:peanut]
    crunchy = p[:nuts] || p[:cashews]

    dish(["Datteri ripieni", cream, crunchy, p[:chocolate]], [
      "Incidi i datteri per il lungo senza dividerli del tutto. Verifica che siano privi di nocciolo e pesa la polpa.",
      cream && "Mescola la #{cream} e distribuiscila con un cucchiaino nelle cavità.",
      crunchy &&
        "Trita grossolanamente una porzione di #{crunchy} e premi la granella dentro i datteri.",
      p[:chocolate] && "Riduci il fondente in scaglie e distribuiscile sul ripieno.",
      "Accosta i lembi di ogni dattero e disponili sul piatto con il ripieno rivolto in alto."
    ])
  end

  def build("mix-frutta", p) do
    crunchy = p[:nuts] || p[:cashews]

    dish(["Mix di #{crunchy}", p[:dried_fruit], p[:chocolate]], [
      "Pesa una porzione di #{crunchy} e spezza a metà i pezzi più grandi.",
      p[:dried_fruit] && "Taglia a pezzetti la frutta essiccata.",
      p[:chocolate] && "Spezzetta il cioccolato fondente con un coltello.",
      "Riunisci gli ingredienti in una ciotolina e mescola."
    ])
  end

  def build("pasta-limone", p) do
    dish(["#{p.pasta} al limone", p[:tahini], p[:vegetable], p[:yeast]], [
      "Pesa la pasta a secco e lessala seguendo la confezione. Conserva una tazza di acqua di cottura.",
      vegetable(p[:vegetable]),
      p[:oil] &&
        "Sbatti l’olio con il succo di limone e un cucchiaio di acqua di cottura per ottenere un’emulsione.",
      p[:tahini] &&
        "Lavora la tahina con il succo di limone. Aggiungi l’acqua di cottura un cucchiaio alla volta finché la crema è fluida.",
      p[:yeast] &&
        "Incorpora il lievito alimentare nel condimento, mescolando per sciogliere i grumi.",
      "Scola la pasta al dente e mescolala energicamente con il condimento fuori dal fuoco. Regola la densità con poca acqua di cottura.",
      p[:vegetable] && "Unisci i broccoli caldi e servi subito."
    ])
  end

  def build("cereali-verdure", p) do
    base = p[:grain] || p[:farro] || p[:warm_rice] || p[:quinoa_mix]
    greens = p[:green_beans] || p[:vegetable] || p[:tomato] || p[:leaves]
    cream = p[:hummus] || p[:tahini]

    dish(["#{base} con #{greens}", cream, p[:lemon], p[:yeast]], [
      p[:warm_rice] && "Scalda il riso precotto secondo le istruzioni della confezione.",
      "Sgrana il cereale già cotto con una forchetta.",
      p[:green_beans] && "Sgocciola i fagiolini già cotti e tagliali a pezzetti.",
      p[:vegetable] &&
        "Dividi i broccoli già cotti in cimette. Scaldali come indicato sulla confezione.",
      p[:tomato] &&
        "Lava i pomodorini e tagliali in quarti. Schiacciane alcuni per raccoglierne il succo.",
      p[:leaves] && "Spezza le foglie di insalata già lavata e mettile sul fondo del piatto.",
      cream && "Stempera #{cream} con poca acqua alla volta per ottenere una salsa morbida.",
      p[:yeast] && "Incorpora il lievito alimentare in scaglie al cereale.",
      "Riunisci il cereale e le verdure nel piatto.",
      cream && "Distribuisci la salsa a filo.",
      season(p)
    ])
  end

  def build("secondo-hummus", p) do
    dish([p[:soy_burger] || p[:falafel], p.hummus, p[:leaves] || p[:tomato], p[:edamame]], [
      p[:falafel] && "Cuoci i falafel seguendo le istruzioni della confezione. Tagliali a metà.",
      p[:soy_burger] &&
        "Cuoci il burger su entrambi i lati in una padella antiaderente fino a completa cottura secondo le istruzioni della confezione.",
      "Lavora l’hummus con un cucchiaino di acqua alla volta fino a renderlo cremoso.",
      p[:lemon] && "Amalgama il succo di limone all’hummus.",
      "Stendi la crema su un lato del piatto con il dorso del cucchiaio.",
      p[:leaves] && "Aggiungi le foglie di insalata già lavata.",
      p[:tomato] && "Lava i pomodorini, tagliali a spicchi e disponili accanto alla crema.",
      p[:edamame] && "Sgocciola gli edamame già pronti e distribuiscili sulla crema.",
      "Servi il secondo caldo con la crema e il contorno."
    ])
  end

  def build("coppa-croccante", p) do
    base = p[:coffee_yogurt] || p[:yogurt] || "bevanda di #{p[:drink]}"

    dish(
      [
        "Coppa di #{base}",
        p[:cereal] || p[:biscuit] || p[:puffed],
        p[:nuts] || p[:trail_mix] || p[:dried_fruit],
        p[:crispies]
      ],
      [
        p[:biscuit] && "Spezza i biscotti in pezzi grossolani.",
        p[:nuts] && "Trita grossolanamente le #{p.nuts}.",
        "Versa la base vegetale in una ciotola.",
        p[:cereal] && "Distribuisci i cereali in superficie.",
        p[:dried_fruit] && "Riduci la frutta essiccata a pezzetti e mescolala alla base.",
        p[:puffed] && "Versa il cereale soffiato sulla coppa appena prima di servirla.",
        p[:biscuit] && "Aggiungi i pezzi di biscotto.",
        p[:nuts] && "Distribuisci la granella sulla coppa.",
        p[:trail_mix] && "Unisci il mix croccante.",
        p[:crispies] && "Completa con i crispies di soia al momento di servire."
      ]
    )
  end

  def build("padellata", p) do
    base = p[:rice] || p[:pasta] || p[:potatoes]
    vegetable = p[:frozen_spinach] || p[:frozen_mushrooms]
    protein = p[:tofu] || p[:tempeh]

    title =
      if base,
        do: ["#{base} in padella con #{vegetable}", protein],
        else: ["Padellata di #{protein} e #{vegetable}"]

    dish(title, [
      p[:rice] && "Pesa il basmati a secco, cuocilo secondo la confezione e sgranalo.",
      p[:pasta] &&
        "Pesa la pasta a secco. Mentre cuociono gli ortaggi lessala al dente e conserva poca acqua di cottura.",
      p[:potatoes] &&
        "Lava e sbuccia le patate. Tagliale a dadini, lessale finché la forchetta entra senza sfaldarle e scolale.",
      aromatics(p),
      p[:frozen_spinach] &&
        "Cuoci gli spinaci ancora surgelati in padella antiaderente seguendo la confezione. Mescola e lascia evaporare l’acqua in eccesso.",
      p[:frozen_mushrooms] && mushrooms(),
      protein &&
        "Taglia a cubetti il #{protein} e fallo dorare a parte in una padella antiaderente, rispettando la cottura indicata in etichetta. Uniscilo agli ortaggi cotti.",
      p[:pasta] && "Scola la pasta e saltala nel condimento con poca acqua di cottura.",
      if(base && !p[:pasta],
        do:
          "Aggiungi alla padella la base già cotta, allargala sul fondo e lasciala dorare prima di mescolare."
      ),
      p[:yeast] && "Fuori dal fuoco distribuisci il lievito alimentare in scaglie."
    ])
  end

  def build("panino-burger", p) do
    dish(["#{p.soy_burger} nel #{p.bread}", p[:hummus], p[:tomato], p[:leaves]], [
      "Cuoci il burger su entrambi i lati in una padella antiaderente fino a completa cottura secondo le istruzioni della confezione.",
      "Scalda il pane tagliato a metà sulla piastra dal lato interno.",
      p[:hummus] && "Spalma l’hummus sulla base del panino.",
      p[:leaves] && "Aggiungi le foglie di insalata già lavata.",
      p[:tomato] && "Lava e affetta i pomodorini, lasciali scolare e disponili sul pane.",
      "Adagia il burger caldo sul ripieno e chiudi il panino."
    ])
  end

  def build("piadipizza", p) do
    dish(["Piadipizza al pomodoro", p[:tofu], p[:artichokes], p[:olives]], [
      "Versa il pomodoro in una padella e fallo restringere fino a ottenere una salsa densa.",
      p[:tofu] &&
        "Asciuga il tofu, sbriciolalo e fallo dorare in una padella antiaderente a parte, seguendo le istruzioni di cottura in etichetta.",
      p[:artichokes] && "Sgocciola i carciofi e affettali sottilmente.",
      p[:olives] && "Taglia le olive denocciolate a rondelle.",
      "Scalda la piadina come indicato sulla confezione. Stendi un velo di salsa, distribuisci la farcitura e copri per un minuto a fuoco basso.",
      p[:oil] && "Completa con un filo d’olio.",
      p[:yeast] && "Aggiungi il lievito alimentare in scaglie fuori dal fuoco."
    ])
  end

  def build(id, p) when id in ["marinara", "marinara-orto"] do
    dish(["Pizza marinara", p[:frozen_mushrooms], p[:leaves]], [
      "Preriscalda il forno come indicato sulla confezione della pizza.",
      aromatics(p),
      p[:frozen_mushrooms] && mushrooms(),
      "Cuoci la marinara in forno fino a completa cottura rispettando le istruzioni della scatola.",
      p[:frozen_mushrooms] && "Distribuisci i funghi ben cotti sulla pizza appena sfornata.",
      p[:yeast] && "Cospargi la pizza di lievito alimentare in scaglie.",
      p[:leaves] && "Servi a parte l’insalata già lavata.",
      p[:lemon] && "Condisci l’insalata con il succo di limone."
    ])
  end

  def build("spuntino-croccante", p) do
    roasted = p[:roasted_soy] || p[:roasted_chickpeas] || p[:roasted_broad_beans]
    nuts = p[:nuts] || p[:cashews]

    dish([roasted, nuts, p[:orange_juice]], [
      p[:roasted_soy] && "Versa la porzione di soia tostata in una ciotolina.",
      p[:roasted_chickpeas] && "Versa i ceci tostati in una ciotolina.",
      p[:roasted_broad_beans] && "Versa le fave tostate in una ciotolina.",
      p[:nuts] && "Pesa le #{p.nuts} e spezzettale grossolanamente.",
      p[:cashews] && "Pesa gli anacardi e spezzettali grossolanamente.",
      nuts && p[:roasted_soy] && "Mescola la frutta secca alla soia croccante.",
      nuts && p[:roasted_chickpeas] && "Unisci la frutta secca ai ceci croccanti.",
      nuts && p[:roasted_broad_beans] && "Unisci la frutta secca alle fave croccanti.",
      p[:orange_juice] && "Accompagna lo spuntino con la spremuta di arancia."
    ])
  end

  def build("coppa-frutta", p) do
    base = p[:yogurt] || p[:coffee_yogurt]

    dish(
      [
        "Coppa di #{base} con #{p.fruit}",
        p[:nuts] || p[:trail_mix],
        p[:crispies] || p[:cereal] || p[:puffed]
      ],
      [
        fruit(p.fruit),
        "Schiaccia metà della frutta sul fondo della ciotola. Versa la base di soia e mescola appena per creare delle striature.",
        "Distribuisci in superficie la frutta rimasta.",
        p[:nuts] && "Trita grossolanamente le #{p.nuts} e distribuiscile sulla frutta.",
        p[:trail_mix] && "Distribuisci il mix croccante sulla frutta.",
        p[:cereal] && "Aggiungi i cereali solo al momento di servire.",
        p[:puffed] && "Completa con il cereale soffiato solo al momento di servire.",
        p[:crispies] && "Completa con i crispies di soia appena prima di servire."
      ]
    )
  end

  def build("pane-caldo", p) do
    dish(["Toast di #{p.sweet_bread} con #{p.fruit} calda", p[:yogurt], p[:nuts]], [
      fruit(p.fruit),
      "Fai ammorbidire la frutta in padella antiaderente con poca acqua. Quando il liquido è evaporato lascia dorare appena.",
      "Tosta il pane su entrambi i lati.",
      p[:yogurt] && "Stendi sul pane un velo di crema di soia e servi il resto in una ciotolina.",
      "Distribuisci la frutta calda sul pane.",
      p[:nuts] && "Guarnisci con le #{p.nuts} tritate."
    ])
  end

  def build(id, p) when id in ["curry-pronto", "curry-basmati"] do
    base = p[:rice] || p[:warm_rice] || p[:grain]

    dish(["#{base} con ceci al curry", p[:dry_chunks], p[:lemon]], [
      p[:rice] && "Pesa il basmati a secco e cuocilo secondo le istruzioni della confezione.",
      p[:warm_rice] && "Scalda il riso precotto secondo le istruzioni della confezione.",
      p[:grain] &&
        "Apri la confezione del cereale già cotto e verifica le indicazioni per servirlo.",
      p[:dry_chunks] &&
        "Pesa a secco e reidrata i bocconcini di piselli. Cuocili a parte secondo le indicazioni in etichetta.",
      p[:oil] && "Condisci il riso con l’olio.",
      "Scalda i ceci al curry seguendo le istruzioni sulla confezione. Schiacciane alcuni per addensare il fondo.",
      p[:dry_chunks] && "Aggiungi i bocconcini cotti al curry e mescola.",
      "Sgrana i chicchi in una ciotola, ricava una conca al centro e versaci i ceci caldi.",
      p[:lemon] && "Aggiungi il succo di limone al momento di servire."
    ])
  end

  def build("burger-contorno", p) do
    dish(
      [p.microwave_burger, p[:legume], p[:warm_potatoes], p[:tomato], p[:vegetable], p[:leaves]],
      [
        p[:warm_potatoes] && "Scalda le patate precotte come indicato in etichetta.",
        p[:vegetable] && "Scalda i broccoli già cotti come da confezione e dividili in cimette.",
        p[:legume] &&
          "Sgocciola i legumi già pronti. Schiacciali con poca acqua fino a ottenere una crema rustica.",
        p[:leaves] && "Disponi l’insalata già lavata sul piatto.",
        p[:tomato] && "Lava e taglia i pomodorini in quarti per il contorno.",
        "Disponi il contorno sul piatto.",
        season(p),
        "Togli i burger dalla confezione e cuocili al microonde seguendo potenza e tempi in etichetta. Servili caldi con il contorno."
      ]
    )
  end

  def build("fiocchi-freddi", p) do
    base = p[:yogurt] || p[:choc_drink] || "bevanda di #{p[:drink]}"

    dish(["Avena da preparare la sera con #{base}", p[:fruit], p[:nuts], p[:cocoa]], [
      "Usa solo fiocchi adatti al consumo senza cottura. Prepara la base la sera prima.",
      p[:cocoa] && "Setaccia il cacao amaro e mescolalo ai fiocchi.",
      "Amalgama i fiocchi con #{base}. Aggiungi poca acqua se necessario per inumidirli tutti. Copri e lascia riposare in frigorifero per una notte.",
      fruit(p[:fruit]),
      "Al mattino mescola la crema di avena.",
      p[:fruit] && "Completa con la frutta appena tagliata o lavata.",
      p[:nuts] && "Trita grossolanamente le #{p.nuts} e distribuiscile sulla crema."
    ])
  end

  def build("saraceno", p) do
    title =
      if p[:fruit],
        do: "Porridge di grano saraceno con #{p.fruit}",
        else: "Porridge di grano saraceno"

    dish([title, p[:nuts], p[:cocoa]], [
      "Sciacqua i chicchi di grano saraceno e cuocili in acqua seguendo i tempi in etichetta. Tieni da parte un po’ dell’acqua prima di scolarli.",
      fruit(p[:fruit]),
      p[:drink] && "Scalda la bevanda di #{p.drink} insieme ai chicchi cotti.",
      p[:cocoa] && "Sciogli il cacao in poca acqua di cottura e incorporalo al grano saraceno.",
      if(p[:fruit],
        do:
          "Schiaccia metà della frutta e uniscila ai chicchi. Scalda mescolando finché il fondo diventa cremoso. Regola la densità con poca acqua di cottura.",
        else:
          "Scalda mescolando finché il fondo diventa cremoso. Regola la densità con poca acqua di cottura."
      ),
      if(p[:fruit],
        do: "Versa in una ciotola e completa con la frutta rimasta.",
        else: "Versa in una ciotola."
      ),
      p[:nuts] && "Trita le #{p.nuts} e cospargile sul porridge."
    ])
  end

  def build(id, p) when id in ["frullato", "frullato-avena"] do
    base = p[:choc_drink] || "bevanda di #{p[:drink]}"
    fresh = p[:banana] || p[:fruit]

    dish(
      [
        "Frullato di #{fresh} con #{base}",
        p[:oats] || p[:nuts],
        p[:peanut] || p[:powder],
        p[:cocoa]
      ],
      [
        if(p[:banana], do: "Sbuccia la banana e taglia la polpa a pezzi.", else: fruit(fresh)),
        p[:nuts] && "Riduci le #{p.nuts} in granella finissima con un tritatutto.",
        p[:oats] &&
          "Usa solo fiocchi di avena adatti al consumo senza cottura. Tritali finemente nel frullatore prima di aggiungere i liquidi.",
        p[:peanut] && "Stempera la crema di arachidi con poca bevanda vegetale.",
        p[:powder] && "Stempera le arachidi in polvere con poca bevanda vegetale.",
        p[:cocoa] && "Setaccia il cacao e scioglilo in un po’ della bevanda.",
        if(p[:banana],
          do:
            "Frulla tutto insieme alla banana e alla #{base} fino a ottenere una crema uniforme. Servi subito.",
          else:
            "Frulla la frutta con la #{base} e il resto degli ingredienti fino a ottenere una crema uniforme. Servi subito."
        )
      ]
    )
  end

  def build("mele-calde", p) do
    dish(["Mela in padella", p.nuts, p[:drink] && "bevanda di #{p.drink}"], [
      "Lava la mela, elimina il torsolo e affettala sottilmente. Trita le #{p.nuts}.",
      "Tosta la frutta a guscio in padella per un minuto e mettila da parte.",
      "Fai ammorbidire la mela nella stessa padella con poca acqua e il coperchio. Toglilo e lascia evaporare l’acqua.",
      p[:drink] &&
        "Versa la bevanda di #{p.drink} nella padella e scalda brevemente per raccogliere il fondo.",
      "Trasferisci in una ciotola e distribuisci sopra la granella."
    ])
  end

  def build("crema-fondente", p) do
    dish(["Crema di tofu vellutato e fondente", p[:cocoa], p[:fruit]], [
      "Sgocciola il tofu vellutato e preparalo come indicato sulla confezione. Lascialo intiepidire se necessario.",
      "Trita il cioccolato e scioglilo a bagnomaria, evitando che l’acqua entri nella ciotola.",
      p[:cocoa] && "Setaccia il cacao amaro sul tofu.",
      "Frulla il tofu, unisci il cioccolato fuso a filo e continua a frullare finché la crema è liscia.",
      "Versa in una coppetta e fai rassodare in frigorifero per circa mezz’ora.",
      fruit(p[:fruit]),
      p[:fruit] && "Guarnisci con la frutta poco prima di servire."
    ])
  end

  def build("coppa", p) do
    dish(
      [
        "Coppa di #{p[:coffee_yogurt] || p[:yogurt]}",
        p[:crispies] || p[:biscuit],
        p[:chocolate],
        p[:nuts]
      ],
      [
        "Mescola la base di soia finché è liscia, poi trasferiscila in una coppa.",
        p[:biscuit] && "Sbriciola i biscotti grossolanamente e distribuiscili sulla crema.",
        p[:chocolate] &&
          "Riduci il fondente in scaglie sottili e incorporane metà alla crema. Distribuisci il resto in superficie.",
        p[:nuts] && "Trita le #{p.nuts} e cospargile sulla crema.",
        p[:crispies] &&
          "Aggiungi i crispies di soia al momento di servire, così restano croccanti."
      ]
    )
  end

  def build("insalata-cremosa", p) do
    pulse = p[:legume] || p[:edamame]

    dish(
      [
        "Insalata di #{pulse}",
        p[:tomato],
        p[:carrot],
        p[:artichokes],
        p[:tahini] || p[:hummus],
        p[:lemon]
      ],
      [
        "Sgocciola i legumi già pronti. Schiacciane un terzo con poca acqua per ottenere una crema.",
        p[:tahini] &&
          "Amalgama la tahina alla crema, stemperandola con poche gocce d’acqua alla volta.",
        p[:hummus] && "Incorpora l’hummus alla crema e mescola fino a renderla omogenea.",
        p[:lemon] && "Aggiungi alla crema il succo di limone.",
        p[:tomato] && "Lava i pomodorini, tagliali in quarti e uniscili ai legumi interi.",
        p[:carrot] &&
          "Lava e spunta le carote. Ricava dei nastri con un pelapatate e uniscili ai legumi interi.",
        p[:artichokes] && "Sgocciola e affetta i carciofi. Uniscili ai legumi interi.",
        p[:leaves] && "Distribuisci l’insalata già lavata sul piatto.",
        "Condisci i legumi con la crema e trasferiscili sul piatto.",
        p[:yeast] && "Completa con il lievito alimentare in scaglie."
      ]
    )
  end

  def build(id, p) when id in ["piadina", "piadina-falafel"] do
    pulse = p[:legume] || p[:edamame]

    dish(
      [
        "Piadina con #{pulse || p[:ready_tofu] || p[:falafel] || p[:hummus]}",
        (pulse || p[:ready_tofu] || p[:falafel]) && p[:hummus],
        p[:tahini],
        p[:tomato],
        p[:carrot],
        p[:leaves]
      ],
      [
        p[:falafel] && "Cuoci i falafel come da confezione e tagliali a metà.",
        pulse &&
          "Sgocciola i legumi già pronti e schiacciali con poca acqua fino a ottenere una crema rustica.",
        p[:hummus] && "Mescola l’hummus con poche gocce d’acqua fino a renderlo spalmabile.",
        p[:tahini] &&
          "Mescola la tahina con poca acqua alla volta per ottenere una salsa morbida.",
        p[:tomato] && "Lava e taglia i pomodorini. Lascia scolare il succo in eccesso.",
        p[:carrot] && "Lava e spunta le carote, poi ricava strisce sottili con il pelapatate.",
        "Scalda la piadina come indicato in etichetta e tienila in caldo.",
        (pulse || p[:hummus] || p[:tahini]) &&
          "Spalma la parte cremosa sulla piadina lasciando liberi i bordi.",
        p[:leaves] && "Stendi le foglie di insalata già lavata.",
        p[:tomato] && "Distribuisci sopra i pomodorini.",
        p[:carrot] && "Adagia i nastri di carote sul ripieno.",
        p[:falafel] && "Disponi i falafel caldi al centro.",
        p[:ready_tofu] &&
          "Taglia a fettine il tofu rosso pronto al consumo e sistemalo al centro.",
        p[:lemon] && "Insaporisci il ripieno con il succo di limone.",
        "Ripiega la piadina e servi subito. Accompagna con il ripieno che non entra nella piega."
      ]
    )
  end

  def build("zuppa", p) do
    topping = p[:roasted_broad_beans] || p[:roasted_chickpeas]

    dish([p.soup, p[:bread] || topping, p[:legume], p[:yeast]], [
      "Scalda la zuppa seguendo tempi e modalità della confezione, mescolando per distribuire il calore.",
      p[:legume] &&
        "Sgocciola i legumi già cotti. Schiacciane metà con un mestolo di zuppa, incorporali tutti e scalda ancora.",
      p[:bread] &&
        "Taglia il pane a dadini e tostali in padella antiaderente finché sono croccanti.",
      "Trasferisci la zuppa calda in una ciotola.",
      p[:yeast] && "Aggiungi il lievito alimentare in scaglie e mescola.",
      p[:bread] && "Distribuisci i crostini in superficie all’ultimo momento.",
      topping &&
        "Spezza grossolanamente una parte dei legumi tostati. Distribuiscili tutti sulla zuppa solo al momento di servire per mantenerli croccanti."
    ])
  end

  def build("pasta-carciofi", p) do
    dish(["#{p.pasta} alla crema di carciofi", p[:lemon], p[:yeast]], [
      "Pesa la pasta a secco e cuocila secondo la confezione. Conserva una tazza d’acqua di cottura.",
      "Sgocciola i carciofi grigliati. Frullane metà con un po’ dell’acqua di cottura, fino a ottenere una crema liscia.",
      p[:yeast] && "Unisci alla crema il lievito alimentare in scaglie.",
      p[:lemon] && "Insaporisci la crema con il succo di limone.",
      "Scola la pasta e amalgamala alla crema, aggiungendo poca acqua se necessario. Completa con i carciofi rimasti tagliati a spicchi."
    ])
  end

  def build("couscous", p) do
    dish([p.couscous, p.legume, p[:vegetable], p[:tomato], p[:lemon]], [
      "Pesa il cous cous a secco. Segui le istruzioni della confezione per quantità d’acqua, cottura e riposo.",
      vegetable(p[:vegetable]),
      "Sgocciola i legumi già pronti e schiacciane alcuni in una ciotola con poca acqua tiepida.",
      p[:tomato] &&
        "Lava e taglia a spicchi i pomodorini. Raccogli il loro succo nella ciotola e aggiungi gli spicchi.",
      season(p),
      "Sgrana il cous cous con una forchetta. Mescolalo con i legumi interi e il condimento.",
      p[:vegetable] && "Completa con le verdure calde e servi."
    ])
  end

  def build("patate-tofu", p) do
    protein = p[:tofu] || p[:tempeh] || p[:herb_tofu]

    dish(["Patate al forno con #{protein}", p[:vegetable], p[:lemon]], [
      "Scalda il forno a 200 °C. Lava, sbuccia e taglia le patate a spicchi sottili. Distribuiscile su carta forno senza sovrapporle.",
      p[:oil] && "Condisci gli spicchi con l’olio e mescolali bene.",
      "Cuoci per circa 30 minuti girando a metà cottura, finché le patate sono dorate e tenere al centro.",
      "Nel frattempo taglia il #{protein} a cubetti. Doralo in padella antiaderente rispettando la cottura indicata in etichetta.",
      vegetable(p[:vegetable]),
      "Riunisci gli ingredienti sul piatto mentre sono ancora caldi.",
      p[:lemon] && "Condisci con il succo di limone prima di servire."
    ])
  end

  def build("tempeh-contorno", p) do
    protein = p[:tempeh] || p[:herb_tofu] || p[:tofu]

    dish(
      [
        "#{protein} dorato",
        p[:warm_potatoes] || p[:quinoa_mix],
        p[:green_beans] || p[:vegetable],
        p[:lemon]
      ],
      [
        p[:warm_potatoes] && "Scalda le patate precotte come indicato in etichetta.",
        p[:quinoa_mix] &&
          "Prepara la quinoa con piselli e mais come indicato sulla confezione e sgranala in una ciotola.",
        p[:oil] && "Distribuisci l’olio sul fondo della padella.",
        "Taglia il #{protein} a fettine. Dorale in padella antiaderente sui due lati seguendo le istruzioni di cottura sulla confezione.",
        p[:green_beans] && "Sgocciola i fagiolini già cotti e scaldali in padella.",
        vegetable(p[:vegetable]),
        "Disponi le fettine accanto al contorno e servi.",
        p[:lemon] && "Completa con il succo di limone."
      ]
    )
  end

  def build("yogurt", p) do
    dish([p.yogurt, p.cereal, p[:puree]], [
      "Mescola la base di soia in una ciotola fino a renderla cremosa.",
      p[:puree] && "Aggiungi la #{p.puree} a cucchiaiate, senza amalgamarla completamente.",
      "Distribuisci i cereali sulla superficie appena prima di mangiare, così restano croccanti."
    ])
  end

  def build("cereali-bevanda", p) do
    dish([p.cereal, "bevanda di #{p.drink}", p[:fruit]], [
      fruit(p[:fruit]),
      "Versa la bevanda di #{p.drink} in una ciotola.",
      if(p[:fruit],
        do: "Unisci la frutta e completa con i cereali.",
        else: "Aggiungi i cereali poco per volta per mantenerli croccanti."
      )
    ])
  end

  def build("pane-frutta", p) do
    spread = p[:nut_spread] || "crema di arachidi"

    dish(
      [
        p[:sweet_bread] || p[:rusks],
        p[:peanut] || p[:powder] || p[:nut_spread],
        p[:fruit] || p[:jam] || p[:compote],
        p[:drink] && "bevanda di #{p.drink}"
      ],
      [
        fruit(p[:fruit]),
        p[:powder] &&
          "Lavora le arachidi in polvere con acqua, un cucchiaino alla volta, fino a ottenere una crema spalmabile.",
        if(p[:rusks],
          do: "Mescola la #{spread} e stendila sulle fette biscottate.",
          else: "Taglia il pane a fette. Mescola la #{spread} e spalmala fino ai bordi."
        ),
        p[:fruit] && "Appoggia la frutta sullo strato di crema, premendo appena.",
        p[:jam] && "Stendi un velo di confettura sulla crema.",
        p[:compote] && "Distribuisci la composta a cucchiaini sulla crema.",
        p[:drink] && "Accompagna con un bicchiere di bevanda di #{p.drink}.",
        if(p[:rusks],
          do: "Servi subito per mantenere la croccantezza.",
          else: "Dividi le fette in triangoli e servi."
        )
      ]
    )
  end

  def build("gallette", p) do
    base = if p[:cakes], do: "gallette", else: "fette biscottate"

    dish(
      [
        p[:cakes] || p[:rusks],
        p[:peanut] || p[:nut_spread],
        p[:jam] || p[:banana] || p[:compote]
      ],
      [
        "Disponi le #{base} su un piatto senza sovrapporle.",
        p[:peanut] && "Mescola la crema di arachidi e distribuiscila in uno strato sottile.",
        p[:nut_spread] && "Mescola la #{p.nut_spread} e distribuiscila in uno strato sottile.",
        p[:jam] && "Spalma la confettura con il dorso di un cucchiaino.",
        p[:compote] && "Stendi un velo di composta con il dorso di un cucchiaino.",
        p[:banana] && "Sbuccia la banana, tagliala a rondelle e appoggiale sulla crema.",
        "Servi subito per mantenere le #{base} croccanti."
      ]
    )
  end

  def build("frutta-crema", p) do
    dish(
      [
        p.fruit,
        p[:peanut] || p[:powder] || p[:chocolate] || p[:nut_spread],
        p[:nuts] || p[:trail_mix]
      ],
      [
        fruit(p.fruit),
        p[:chocolate] && "Riduci il fondente in scaglie sottili e distribuiscilo sulla frutta.",
        p[:trail_mix] && "Aggiungi il mix croccante alla frutta poco prima di servire.",
        p[:powder] &&
          "Stemperando le arachidi in polvere con poca acqua ottieni una salsa. Distribuiscila sulla frutta.",
        p[:peanut] &&
          "Lavora la crema di arachidi con qualche goccia d’acqua tiepida e versala a filo sulla frutta.",
        p[:nut_spread] &&
          "Mescola la #{p.nut_spread} fino a renderla omogenea e versala a filo sulla frutta.",
        p[:nuts] &&
          "Trita grossolanamente le #{p.nuts} e distribuiscile sulla frutta per dare croccantezza."
      ]
    )
  end

  def build("frutta-yogurt", p) do
    dish([p.yogurt, p.fruit, p[:nuts]], [
      fruit(p.fruit),
      "Metti da parte qualche pezzo di frutta. Alterna il resto alla base di soia in un bicchiere e guarnisci con la frutta tenuta da parte.",
      p[:nuts] && "Trita le #{p.nuts} e distribuiscile in superficie."
    ])
  end

  def build("porridge", p) do
    liquid =
      if p[:drink],
        do: "la bevanda di #{p.drink}",
        else: "circa 3,5 ml di acqua per grammo di fiocchi"

    dish(
      [
        "porridge",
        p[:drink] && "bevanda di #{p.drink}",
        p[:fruit] || p[:puree],
        p[:peanut] || p[:nut_spread]
      ],
      [
        fruit(p[:fruit]),
        "Tosta brevemente i fiocchi in un pentolino. Unisci #{liquid}.",
        p[:fruit] && "Aggiungi metà della frutta per addolcire la base.",
        "Cuoci dolcemente secondo la confezione, mescolando finché i fiocchi sono morbidi. Se si asciugano troppo aggiungi poca acqua.",
        p[:puree] && "A fuoco spento incorpora la #{p.puree}.",
        p[:peanut] &&
          "Stempera la crema di arachidi in un cucchiaio di porridge caldo e incorporala.",
        p[:nut_spread] &&
          "Stempera la #{p.nut_spread} in un cucchiaio di porridge caldo e incorporala.",
        p[:fruit] && "Completa con la frutta rimasta."
      ]
    )
  end

  def build("biscotti", _) do
    dish(["Biscotti morbidi di banana e avena"], [
      "Scalda il forno statico a 180 °C. Pesa la polpa di banana matura e schiacciala fino a ottenere una purea.",
      "Incorpora i fiocchi e lascia riposare 5 minuti per farli idratare. Forma dischetti sottili su carta forno.",
      "Cuoci per circa 15 minuti fino a doratura dei bordi. Lascia intiepidire prima di staccarli."
    ])
  end

  def build("french-toast", p) do
    dish(["French toast di #{p.sweet_bread}", "banana", p[:nuts]], [
      "Pesa la polpa di banana. Tagliane metà a fettine, schiaccia il resto e diluiscilo con la bevanda di #{p.drink}.",
      "Passa brevemente le fette di pane nel composto sui due lati. Scalda una padella antiaderente.",
      p[:oil] && "Distribuisci l’olio in un velo sottile.",
      "Dora le fette su entrambi i lati a fuoco medio. Scalda la banana a fettine con la crema rimasta e servila sul pane.",
      p[:nuts] && "Guarnisci con le #{p.nuts} tritate."
    ])
  end

  def build("tofu-strapazzato", p) do
    dish(["#{p.tofu} strapazzato", p.tomato, p.bread], [
      "Lava e dimezza i pomodorini. Falli ammorbidire coperti in una padella antiaderente con poca acqua e schiacciane alcuni.",
      "Tampona il tofu, sbriciolalo nel fondo e cuocilo secondo le istruzioni della confezione, finché il liquido si restringe.",
      "Tosta il pane e coprilo con il tofu caldo."
    ])
  end

  def build("bowl", p) do
    dressing = if p[:hummus], do: "l’hummus", else: "la tahina"

    dish(["Bowl di #{p.grain}", p.pulse, p[:edamame], p[:hummus] || p[:tahini], p[:tomato]], [
      "Usa solo cereali e legumi pronti da mangiare. Sgocciola i legumi e sgrana il cereale con una forchetta.",
      "Lavora #{dressing} con poca acqua alla volta fino a ottenere una salsa morbida. Mescolala ai legumi e distribuiscili sul cereale.",
      p[:tomato] && "Lava i pomodorini e tagliali a metà. Distribuiscili sulla bowl."
    ])
  end

  def build("riso-mais", p) do
    dish([p.warm_rice, p.legume, p[:corn], p[:tahini], p[:lemon]], [
      "Scalda il riso già precotto seguendo le istruzioni della confezione e sgranalo.",
      "Sgocciola i legumi già pronti. Schiacciane un terzo con poca acqua calda per ottenere una crema.",
      p[:corn] && "Sgocciola il mais e uniscilo ai legumi interi.",
      p[:tahini] &&
        "Mescola la tahina nella crema di legumi e allunga con poca acqua se necessario.",
      p[:lemon] && "Insaporisci la crema con il succo di limone.",
      "Mescola il riso caldo con la crema e distribuisci i legumi rimasti in superficie."
    ])
  end

  def build(id, p) when id in ["insalata-farro", "insalata-cereali"] do
    grain = p[:grain] || p[:farro] || p[:quinoa_mix]

    dish(
      [
        "Insalata di #{grain}",
        p[:legume] || p[:edamame] || p[:ready_tofu],
        p[:green_beans],
        p[:tomato],
        p[:corn],
        p[:carrot],
        p[:olives],
        p[:lemon]
      ],
      [
        "Usa solo prodotti già pronti da mangiare per questa insalata. Sgrana il cereale con una forchetta.",
        if(p[:ready_tofu],
          do: "Sbriciola il tofu rosso pronto al consumo sul fondo della ciotola.",
          else: "Sgocciola i legumi e mettili in una ciotola."
        ),
        p[:green_beans] &&
          "Sgocciola i fagiolini già cotti, tagliali a pezzi e uniscili ai legumi.",
        p[:corn] && "Sgocciola il mais e aggiungilo nella ciotola.",
        p[:carrot] &&
          "Lava e spunta le carote. Riducile a nastri sottili con un pelapatate e aggiungile nella ciotola.",
        if(map_size(p) == 2 and is_nil(p[:ready_tofu]),
          do:
            "Schiaccia metà dei legumi con poca acqua fino a ottenere una crema rustica che leghi i chicchi."
        ),
        p[:tomato] &&
          "Lava i pomodorini, tagliali a spicchi e schiacciane alcuni nella ciotola per raccogliere il succo.",
        p[:olives] && "Taglia le olive denocciolate a rondelle e uniscile al resto.",
        season(p),
        "Incorpora il cereale, mescola delicatamente e servi."
      ]
    )
  end

  def build("crema-legumi", p) do
    dish(["Crema di #{p.legume}", p[:lemon], p[:carrot], p[:bread]], [
      "Sgocciola i legumi già cotti e pronti da mangiare. Schiacciali con una forchetta e incorpora poca acqua fino a ottenere una crema densa.",
      season(p),
      p[:carrot] && "Lava e spunta le carote. Tagliale a bastoncini da intingere nella crema.",
      p[:bread] && "Ricava delle strisce di pane e servile con la crema."
    ])
  end

  def build("tartine", p) when is_map_key(p, :cakes) or is_map_key(p, :savory_spread) do
    spread = p[:hummus] || p[:savory_spread]

    dish(["Tartine di #{p[:cakes] || p[:bread]}", spread, p[:tomato]], [
      p[:cakes] && "Distribuisci le gallette sul piatto senza sovrapporle.",
      p[:bread] && "Taglia il pane in fette sottili.",
      "Mescola la crema e stendila in modo uniforme sulla base.",
      p[:tomato] && "Lava e taglia i pomodorini. Lasciali scolare e disponili sulla crema.",
      "Servi subito per evitare che la base si ammorbidisca."
    ])
  end

  def build(id, p) when id in ["panino-hummus", "tartine"] do
    base = if id == "tartine", do: "Tartine di #{p.bread}", else: "Panino di #{p.bread}"

    dish([base, p.hummus, p[:tomato], p[:carrot], p[:leaves]], [
      "Taglia il pane e distribuisci l’hummus in uno strato uniforme.",
      p[:leaves] && "Stendi le foglie di insalata già lavata sulla crema.",
      p[:carrot] &&
        "Lava e spunta le carote. Ricava dei nastri con un pelapatate e ripiegali sul pane.",
      tomatoes(p),
      if(id == "tartine",
        do: "Taglia in piccoli triangoli e servi subito.",
        else: "Chiudi il panino, premi leggermente e taglialo in due."
      )
    ])
  end

  def build(id, p) when id in ["panino-edamame", "pane-legumi"] do
    filling = p[:edamame] || p[:legume]

    dish([p.bread, "crema di #{filling}", p[:tomato], p[:olives], p[:leaves]], [
      "Sgocciola i legumi già pronti da mangiare. Schiacciali con una forchetta e poca acqua, lasciando alcuni pezzi interi.",
      p[:olives] && "Trita le olive denocciolate e incorporale nella crema.",
      season(p),
      p[:leaves] && "Distribuisci le foglie di insalata già lavata sul pane.",
      "Spalma la crema sul pane e forma dei solchi con il dorso di un cucchiaio.",
      tomatoes(p)
    ])
  end

  def build("pasta-pesto", p) do
    dish(["#{p.pasta} con #{p.pesto}"], [
      "Pesa la pasta a secco e cuocila secondo le istruzioni della confezione. Tieni da parte un po’ di acqua di cottura.",
      "Stempera il pesto in una ciotola con poca acqua di cottura. Scola la pasta e mescolala al pesto fuori dal fuoco."
    ])
  end

  def build("pasta-pomodoro", %{ready_sauce: sauce} = p) do
    dish(["#{p.pasta} con #{sauce}"], [
      "Pesa la pasta a secco e lessala seguendo la confezione. Tieni da parte poca acqua di cottura.",
      "Scalda il condimento già pronto seguendo le istruzioni della confezione.",
      "Scola la pasta e mescolala al sugo caldo. Aggiungi un cucchiaio di acqua di cottura se il sugo è troppo denso."
    ])
  end

  def build("pasta-pomodoro", p) do
    sauce = if p[:tomato], do: "ai pomodorini", else: "al pomodoro"

    dish(["#{p.pasta} #{sauce}", p[:olives]], [
      "Pesa la pasta a secco e cuocila seguendo la confezione.",
      p[:sauce] &&
        "Intanto fai sobbollire il pomodoro in un tegame per una decina di minuti, finché vela il cucchiaio.",
      p[:tomato] &&
        "Lava e dimezza i pomodorini. Lasciali appassire coperti in padella con poca acqua e schiacciali per ricavare il sugo.",
      p[:olives] && "Taglia le olive denocciolate a metà e uniscile al pomodoro.",
      "Scola la pasta al dente e mescolala nel sugo con poca acqua di cottura.",
      p[:oil] && "Completa con l’olio a crudo."
    ])
  end

  def build("pasta-hummus", p) do
    dish(["#{p.pasta} con #{p.hummus}", p[:tomato], p[:lemon]], [
      "Pesa la pasta a secco e cuocila secondo la confezione. Tieni un po’ d’acqua di cottura.",
      "Lavora l’hummus con poca acqua di cottura alla volta, fino a ottenere una crema che cola dal cucchiaio.",
      p[:lemon] && "Aggiungi alla crema il succo di limone.",
      "Scola la pasta e incorporala alla crema fuori dal fuoco.",
      p[:tomato] && "Lava i pomodorini, tagliali in quarti e distribuiscili sulla pasta."
    ])
  end

  def build("pasta-ragu-secco", p) do
    dish(["#{p.pasta} al ragù di legumi"], [
      aromatics(p),
      "Porta il pomodoro a leggero bollore. Aggiungi il preparato secco per ragù con l’acqua necessaria, seguendo le dosi e i tempi di cottura indicati in etichetta.",
      "Nel frattempo pesa la pasta a secco e cuocila secondo la confezione. Scolala al dente e mescolala al ragù ben cotto."
    ])
  end

  def build("pasta-ragu", p) do
    dish(["#{p.pasta} al ragù di #{p.tofu}"], [
      aromatics(p),
      "Asciuga il tofu, sbriciolalo finemente e lascialo dorare in padella antiaderente. Aggiungi il pomodoro.",
      "Fai sobbollire a fuoco lento finché il ragù si addensa, rispettando la cottura del tofu indicata sulla confezione.",
      "Pesa la pasta a secco, cuocila a parte secondo la confezione, scolala al dente e saltala nel ragù."
    ])
  end

  def build("pasta-legumi", p) do
    sauce = if p[:sauce], do: " al pomodoro", else: ""

    dish(["#{p.pasta} con crema di #{p.legume}#{sauce}"], [
      "Pesa la pasta a secco e cuocila secondo la confezione. Tieni da parte una tazza d’acqua di cottura.",
      aromatics(p),
      p[:sauce] && "Fai restringere il pomodoro a fuoco dolce in padella.",
      "Sgocciola i legumi già cotti. Schiacciane metà con poca acqua di cottura fino a ottenere una crema e scaldala in padella con quelli interi.",
      "Scola la pasta al dente e finisci di cuocerla nella crema. Aggiungi un po’ dell’acqua tenuta da parte per legare il tutto."
    ])
  end

  def build("riso-legumi", p) do
    dish(["Basmati", p.legume, p[:vegetable], p[:sauce]], [
      "Pesa il basmati a secco, cuocilo secondo la confezione e sgranalo.",
      aromatics(p),
      vegetable(p[:vegetable]),
      p[:sauce] && "Unisci il pomodoro in padella e fallo restringere a fuoco dolce.",
      "Sgocciola i legumi già cotti. Schiacciane una parte con poca acqua calda e scaldala insieme ai legumi interi in padella.",
      "Salta il riso con la crema di legumi fino ad assorbimento del liquido in eccesso."
    ])
  end

  def build("riso-tofu", p) do
    dressing = list([p[:peanut] || p[:tahini], p[:soy_sauce], p[:lemon]])
    protein = p[:tofu] || p[:tempeh]

    dish(
      [
        "Basmati con #{protein}",
        p[:vegetable],
        p[:peanut] || p[:tahini],
        p[:soy_sauce],
        p[:lemon]
      ],
      [
        "Pesa il basmati a secco. Cuocilo secondo la confezione e sgranalo.",
        "Asciuga il #{protein} e taglialo a cubetti. Doralo in padella antiaderente secondo le indicazioni della confezione e mettilo da parte.",
        vegetable(p[:vegetable]),
        "Mescola #{dressing} con poca acqua calda. Rimetti il #{protein} in padella, aggiungi il condimento e fai insaporire brevemente. Servi sul riso."
      ]
    )
  end

  def build("patate-legumi", p) do
    dish(["Patate in umido", p[:legume] || p[:dry_chunks], p[:sauce]], [
      p[:dry_chunks] &&
        "Pesa i bocconcini di piselli a secco, reidratali e cuocili a parte secondo le indicazioni della confezione.",
      "Lava e sbuccia le patate. Tagliale a dadini di circa un centimetro per una cottura uniforme.",
      aromatics(p),
      "Metti le patate in un tegame, coprile a filo con acqua calda e lascia sobbollire finché sono tenere anche al centro.",
      p[:sauce] && "Aggiungi il pomodoro e lascia ridurre il fondo per una decina di minuti.",
      "Schiaccia qualche cubetto per addensare il fondo.",
      p[:legume] && "Unisci i legumi già cotti e sgocciolati, scalda il tutto e servi.",
      p[:dry_chunks] &&
        "Unisci i bocconcini di piselli ben cotti e lasciali insaporire nel fondo caldo."
    ])
  end

  defp mushrooms do
    "Versa i funghi ancora surgelati nella padella e cuocili completamente secondo le istruzioni in etichetta. Lascia evaporare l’acqua prima di toglierli dal fuoco."
  end

  defp dish(parts, steps), do: {String.capitalize(list(parts)), Enum.reject(steps, &is_nil/1)}

  defp list(parts) do
    case Enum.reject(parts, &is_nil/1) do
      [one] ->
        one

      many ->
        {last, rest} = List.pop_at(many, -1)
        Enum.join(rest, ", ") <> " e " <> last
    end
  end

  defp fruit("mela"), do: "Lava la mela, elimina il torsolo e tagliala a dadini."
  defp fruit("banana"), do: "Sbuccia la banana e tagliala a rondelle."
  defp fruit("lamponi freschi"), do: "Sciacqua i lamponi e asciugali delicatamente."
  defp fruit(nil), do: nil

  defp tomatoes(%{tomato: _}),
    do: "Lava i pomodorini, affettali e lasciali scolare prima di disporli sul pane."

  defp tomatoes(_), do: nil

  defp season(%{oil: _, lemon: _}),
    do: "Emulsiona l’olio con il succo di limone e mescola il condimento al resto."

  defp season(%{oil: _}), do: "Condisci con l’olio e mescola."
  defp season(%{lemon: _}), do: "Insaporisci con il succo di limone e mescola."
  defp season(_), do: nil

  defp vegetable("carote"),
    do: "Lava le carote, tagliale a nastri e falle ammorbidire in padella con poca acqua."

  defp vegetable("broccoli"),
    do: "Dividi i broccoli già cotti in cimette e scaldali in padella con poca acqua."

  defp vegetable(nil), do: nil

  defp aromatics(%{soffritto: _} = p) do
    liquid = if p[:oil], do: "l’olio", else: "poca acqua"

    "Fai appassire il soffritto in padella con #{liquid}, rispettando le istruzioni della confezione."
  end

  defp aromatics(%{oil: _}), do: "Scalda l’olio in una padella larga."
  defp aromatics(_), do: nil
end
