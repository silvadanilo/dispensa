defmodule Dispensa.DynamicRecipes.PantryInstructions.Mains do
  @moduledoc "Preparation steps for flexible lunch and dinner recipes."
  import Dispensa.DynamicRecipes.PantryInstructions,
    only: [dish: 2, list: 1, season: 1, tomatoes: 1]

  def build("bowl", p) do
    dressing = if p[:hummus], do: "l’hummus", else: "la tahina"

    dish(["Bowl di #{p.grain}", p.pulse, p[:edamame], p[:hummus] || p[:tahini], p[:tomato]], [
      "Usa solo cereali e legumi pronti da mangiare. Sgocciola i legumi e sgrana il cereale con una forchetta.",
      "Lavora #{dressing} con poca acqua alla volta fino a ottenere una salsa morbida. Mescolala ai legumi e distribuiscili sul cereale.",
      p[:tomato] && "Lava i pomodorini e tagliali a metà. Distribuiscili sulla bowl."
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
        p[:carrot] && "Lava e spunta le carote. Riducile a nastri e posale sui chicchi.",
        "Scola leggermente il kimchi vegano, taglialo a bocconi e uniscilo alla bowl.",
        p[:powder] &&
          "Lavora le arachidi in polvere con acqua, un cucchiaino alla volta. Distribuisci la crema a filo sul piatto."
      ]
    )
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

  def build(id, p) when id in ["curry-pronto", "curry-basmati"] do
    base = p[:rice] || p[:warm_rice] || p[:grain]

    dish(["#{base} con ceci al curry", p[:dry_chunks], p[:lemon]], [
      p[:rice] && "Pesa il #{p.rice} a secco e cuocilo secondo le istruzioni della confezione.",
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

  def build("insalata-pesto", p) do
    dressing = p[:pesto] || p[:savory_spread]

    dish(["Insalata di #{p.legume} con #{dressing}", p[:tomato], p[:bread]], [
      "Sgocciola i legumi già cotti e pronti da mangiare. Schiacciane un cucchiaio in una ciotola.",
      "Incorpora il condimento ai legumi schiacciati e diluisci con poca acqua fino a ottenere una crema che vela il cucchiaio.",
      p[:tomato] &&
        "Lava i pomodorini e tagliali in quarti sopra la ciotola per raccogliere il succo.",
      "Aggiungi i legumi interi e mescola delicatamente per distribuirvi la crema.",
      p[:leaves] && "Servi sulle foglie di insalata già lavata.",
      p[:bread] && "Accompagna con il pane, da intingere nel condimento rimasto."
    ])
  end

  def build("legumi-sugo", p) do
    sauce = if p[:ready_sauce], do: "con #{p.ready_sauce}", else: "al pomodoro"

    dish(["#{p.legume} in umido #{sauce}", p[:bread]], [
      "Sgocciola i legumi già cotti. Schiacciane una parte con poca acqua per legare il fondo.",
      aromatics(p),
      p[:sauce] &&
        "Versa la passata sul soffritto e falla restringere a fuoco dolce per circa dieci minuti.",
      p[:ready_sauce] && "Scalda il sugo pronto secondo le indicazioni in etichetta.",
      "Mescola i legumi schiacciati al sugo, poi unisci quelli interi. Scalda mescolando finché il fondo li avvolge.",
      p[:bread] && "Servi con il pane a fette per raccogliere il sugo."
    ])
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

  def build("insalata-patate", p) do
    dish(
      [
        "Insalata tiepida di #{p.warm_potatoes}",
        p[:legume] || p[:edamame],
        p[:green_beans] || p[:tomato],
        p[:lemon] || p[:tahini] || p[:pesto] || p[:hummus]
      ],
      [
        "Scalda le patate già cotte secondo le indicazioni della confezione. Dividi i pezzi più grandi.",
        "Sgocciola i legumi già cotti. Schiacciane un cucchiaio con un po’ di acqua calda per legare l’insalata.",
        p[:lemon] && "Mescola il succo di limone alla crema di legumi.",
        p[:tahini] && "Stempera la tahina nella crema di legumi e diluisci con poca acqua.",
        p[:hummus] &&
          "Lavora l’hummus con la crema di legumi, aggiungendo poca acqua per ottenere una salsa morbida.",
        p[:pesto] && "Aggiungi il pesto alla crema di legumi e amalgama senza scaldarlo.",
        p[:green_beans] && "Sgocciola i fagiolini già cotti e tagliali a metà.",
        p[:tomato] && "Lava i pomodorini e tagliali in quarti.",
        "Mescola le patate tiepide alla crema, incorpora gli altri ingredienti e servi."
      ]
    )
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

  def build("padellata", p) do
    base = p[:rice] || p[:pasta] || p[:potatoes]
    vegetable = p[:frozen_spinach] || p[:frozen_mushrooms]
    protein = p[:tofu] || p[:tempeh]

    title =
      if base,
        do: ["#{base} in padella con #{vegetable}", protein],
        else: ["Padellata di #{protein} e #{vegetable}"]

    dish(title, [
      p[:rice] && "Pesa il #{p.rice} a secco, cuocilo secondo la confezione e sgranalo.",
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

  def build(id, p) when id in ["panino-edamame", "pane-legumi"] do
    filling = p[:edamame] || p[:legume]

    dish(
      [
        p.bread,
        "crema di #{filling}",
        p[:tomato],
        p[:olives],
        p[:leaves],
        p[:pesto] || p[:savory_spread]
      ],
      [
        "Sgocciola i legumi già pronti da mangiare. Schiacciali con una forchetta e poca acqua, lasciando alcuni pezzi interi.",
        p[:olives] && "Trita le olive denocciolate e incorporale nella crema.",
        p[:pesto] && "Incorpora il pesto nella crema di legumi con una forchetta.",
        p[:savory_spread] && "Amalgama la #{p.savory_spread} ai legumi.",
        season(p),
        p[:leaves] && "Distribuisci le foglie di insalata già lavata sul pane.",
        "Spalma la crema sul pane e forma dei solchi con il dorso di un cucchiaio.",
        tomatoes(p)
      ]
    )
  end

  def build("pasta-tofu", p) do
    tofu = p[:tofu] || p[:silken] || p[:herb_tofu] || p[:smoked_tofu]

    dish(["#{p.pasta} con crema di #{tofu}", p[:olives] || p[:pesto], p[:yeast], p[:nuts]], [
      "Pesa la pasta a secco e cuocila secondo i tempi della confezione. Conserva una tazza di acqua di cottura.",
      "Sgocciola il #{tofu} e preparalo secondo le indicazioni in etichetta, compresa l’eventuale cottura.",
      p[:nuts] && "Trita le #{p.nuts} e tosta brevemente la granella in un padellino asciutto.",
      p[:olives] &&
        "Sgocciola le olive denocciolate. Tagliane metà a rondelle e tienile da parte. Metti il resto nel bicchiere del frullatore.",
      "Trasferisci il tofu nel bicchiere del frullatore. Frullalo versando poca acqua di cottura alla volta fino a ottenere una crema liscia.",
      p[:yeast] && "Mescola alla crema il lievito alimentare in scaglie.",
      p[:pesto] && "Unisci il pesto alla crema senza scaldarlo.",
      "Scola la pasta e amalgamala alla crema fuori dal fuoco. Se necessario, ammorbidisci la salsa con altra acqua di cottura.",
      p[:olives] && "Distribuisci le rondelle di olive sulla pasta.",
      p[:nuts] && "Completa con la granella tostata."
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

  def build("pasta-hummus", p) do
    dish(["#{p.pasta} con #{p.hummus}", p[:tomato], p[:lemon]], [
      "Pesa la pasta a secco e cuocila secondo la confezione. Tieni un po’ d’acqua di cottura.",
      "Lavora l’hummus con poca acqua di cottura alla volta, fino a ottenere una crema che cola dal cucchiaio.",
      p[:lemon] && "Aggiungi alla crema il succo di limone.",
      "Scola la pasta e incorporala alla crema fuori dal fuoco.",
      p[:tomato] && "Lava i pomodorini, tagliali in quarti e distribuiscili sulla pasta."
    ])
  end

  def build("pastina-legumi", p) do
    dish(["#{p.small_pasta} in brodo con #{p.legume}"], [
      "Sgocciola i legumi già cotti. Schiacciane metà in pentola, copri con acqua e porta a bollore.",
      "Pesa la pastina a secco e cuocila nel brodo per il tempo indicato sulla confezione. Mescola e aggiungi acqua calda se serve.",
      "Unisci i legumi interi negli ultimi minuti e servili ben caldi.",
      p[:oil] && "Completa con un filo d’olio."
    ])
  end

  def build("pasta-cremosa", p) do
    dish(["#{p.pasta} con broccoli e #{p.cooking_cream}"], [
      "Pesa la pasta a secco e lessala seguendo la confezione.",
      vegetable(p.vegetable),
      "Aggiungi la crema da cucina ai broccoli e scaldala a fuoco dolce senza farla bollire.",
      "Scola la pasta e mescolala al condimento."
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

  def build("pasta-ragu", p) do
    dish(["#{p.pasta} al ragù di #{p.tofu}"], [
      aromatics(p),
      "Asciuga il tofu, sbriciolalo finemente e lascialo dorare in padella antiaderente. Aggiungi il pomodoro.",
      "Fai sobbollire a fuoco lento finché il ragù si addensa, rispettando la cottura del tofu indicata sulla confezione.",
      "Pesa la pasta a secco, cuocila a parte secondo la confezione, scolala al dente e saltala nel ragù."
    ])
  end

  def build("pasta-ragu-secco", p) do
    dish(["#{p.pasta} al ragù di legumi", p[:frozen_mushrooms]], [
      aromatics(p),
      p[:frozen_mushrooms] &&
        "Cuoci completamente i funghi ancora surgelati in una padella a parte, secondo la confezione, finché l’acqua è evaporata.",
      "Porta il pomodoro a leggero bollore. Aggiungi il preparato secco per ragù con l’acqua necessaria, seguendo le dosi e i tempi di cottura indicati in etichetta.",
      "Nel frattempo pesa la pasta a secco e cuocila secondo la confezione. Scolala al dente e mescolala al ragù ben cotto.",
      p[:frozen_mushrooms] && "Unisci i funghi.",
      p[:yeast] && "Cospargi con il lievito alimentare in scaglie."
    ])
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

  def build("riso-legumi", p) do
    dish([p.rice, p.legume, p[:vegetable], p[:sauce]], [
      "Pesa il #{p.rice} a secco, cuocilo secondo la confezione e sgranalo.",
      aromatics(p),
      vegetable(p[:vegetable]),
      p[:sauce] && "Unisci il pomodoro in padella e fallo restringere a fuoco dolce.",
      "Sgocciola i legumi già cotti. Schiacciane una parte con poca acqua calda e scaldala insieme ai legumi interi in padella.",
      "Salta il riso con la crema di legumi fino ad assorbimento del liquido in eccesso."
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

  def build("riso-tofu", p) do
    dressing = list([p[:peanut] || p[:tahini], p[:soy_sauce], p[:lemon]])
    protein = p[:tofu] || p[:tempeh]

    dish(
      [
        "#{p.rice} con #{protein}",
        p[:vegetable],
        p[:peanut] || p[:tahini],
        p[:soy_sauce],
        p[:lemon]
      ],
      [
        "Pesa il #{p.rice} a secco. Cuocilo secondo la confezione e sgranalo.",
        "Asciuga il #{protein} e taglialo a cubetti. Doralo in padella antiaderente secondo le indicazioni della confezione e mettilo da parte.",
        vegetable(p[:vegetable]),
        "Mescola #{dressing} con poca acqua calda. Rimetti il #{protein} in padella, aggiungi il condimento e fai insaporire brevemente. Servi sul riso."
      ]
    )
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

  def build("zuppa", p) do
    topping = p[:roasted_broad_beans] || p[:roasted_chickpeas]

    dish([p.soup, p[:bread] || topping || p[:nuts] || p[:pesto], p[:legume], p[:yeast]], [
      "Scalda la zuppa seguendo tempi e modalità della confezione, mescolando per distribuire il calore.",
      p[:legume] &&
        "Sgocciola i legumi già cotti. Schiacciane metà con un mestolo di zuppa, incorporali tutti e scalda ancora.",
      p[:bread] &&
        "Taglia il pane a dadini e tostali in padella antiaderente finché sono croccanti.",
      p[:nuts] &&
        "Trita grossolanamente le #{p.nuts} e tosta la granella in padella asciutta finché diventa profumata.",
      "Trasferisci la zuppa calda in una ciotola.",
      p[:yeast] && "Aggiungi il lievito alimentare in scaglie e mescola.",
      p[:pesto] &&
        "Stempera il pesto in un cucchiaio di zuppa. Distribuiscilo a spirale in superficie senza riportare a bollore.",
      p[:nuts] && "Aggiungi la granella tostata all’ultimo momento.",
      p[:bread] && "Distribuisci i crostini in superficie all’ultimo momento.",
      topping &&
        "Spezza grossolanamente una parte dei legumi tostati. Distribuiscili tutti sulla zuppa solo al momento di servire per mantenerli croccanti."
    ])
  end

  defp mushrooms do
    "Versa i funghi ancora surgelati nella padella e cuocili completamente secondo le istruzioni in etichetta. Lascia evaporare l’acqua prima di toglierli dal fuoco."
  end

  defp vegetable("carote"),
    do: "Lava le carote, tagliale a nastri e falle ammorbidire in padella con poca acqua."

  defp vegetable("broccoli"),
    do: "Dividi i broccoli già cotti in cimette e scaldali in padella con poca acqua."

  defp vegetable(nil), do: nil

  defp aromatics(%{soffritto: "pasta aromatica"} = p) do
    liquid = if p[:oil], do: "l’olio e poca acqua", else: "poca acqua"
    "Sciogli la pasta aromatica in padella con #{liquid} a fuoco dolce."
  end

  defp aromatics(%{soffritto: _} = p) do
    liquid = if p[:oil], do: "l’olio", else: "poca acqua"

    "Trita gli ortaggi del soffritto se sono interi e falli appassire in padella con #{liquid}, rispettando le istruzioni della confezione."
  end

  defp aromatics(%{oil: _}), do: "Scalda l’olio in una padella larga."
  defp aromatics(_), do: nil
end
