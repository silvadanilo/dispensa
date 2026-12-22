defmodule Dispensa.DynamicRecipes.PantryInstructions.BreakfastAndSnacks do
  @moduledoc "Preparation steps for flexible breakfasts and snacks."
  import Dispensa.DynamicRecipes.PantryInstructions, only: [dish: 2, season: 1]

  def build("biscotti", _) do
    dish(["Biscotti morbidi di banana e avena"], [
      "Scalda il forno statico a 180 °C. Pesa la polpa di banana matura e schiacciala fino a ottenere una purea.",
      "Incorpora i fiocchi e lascia riposare 5 minuti per farli idratare. Forma dischetti sottili su carta forno.",
      "Cuoci per circa 15 minuti fino a doratura dei bordi. Lascia intiepidire prima di staccarli."
    ])
  end

  def build("cereali-bevanda", p) do
    drink = p[:choc_drink] || "bevanda di #{p.drink}"

    dish([p.cereal, drink, p[:fruit]], [
      fruit(p[:fruit]),
      "Versa la #{drink} in una ciotola.",
      if(p[:fruit],
        do: "Unisci la frutta e completa con i cereali.",
        else: "Aggiungi i cereali poco per volta per mantenerli croccanti."
      )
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

  def build("coppa-frutta", p) do
    base = p[:yogurt] || p[:coffee_yogurt]

    dish(
      [
        "Coppa di #{base} con #{p.fruit}",
        p[:nuts] || p[:trail_mix],
        p[:crispies] || p[:cereal] || p[:puffed]
      ],
      [
        fruit_base(p),
        "Versa la base di soia sulla polpa e mescola appena per creare delle striature.",
        "Distribuisci in superficie la frutta rimasta.",
        p[:nuts] && "Trita grossolanamente le #{p.nuts} e distribuiscile sulla frutta.",
        p[:trail_mix] && "Distribuisci il mix croccante sulla frutta.",
        p[:cereal] && "Aggiungi i cereali solo al momento di servire.",
        p[:puffed] && "Completa con il cereale soffiato solo al momento di servire.",
        p[:crispies] && "Completa con i crispies di soia appena prima di servire."
      ]
    )
  end

  def build("crema-cacao", p) do
    dish(["Crema di tofu vellutato al cacao", p[:fruit]], [
      "Sgocciola il tofu vellutato e preparalo secondo le istruzioni della confezione. Lascialo intiepidire se necessario.",
      "Setaccia il cacao amaro e lavoralo con lo sciroppo d’acero e un cucchiaio di tofu fino a sciogliere i grumi.",
      "Frulla la pasta di cacao con il resto del tofu. Raccogli la crema dai bordi e frulla ancora fino a renderla liscia.",
      "Versa in una coppetta e fai raffreddare in frigorifero per circa 25 minuti. La crema rimarrà morbida.",
      fruit(p[:fruit]),
      p[:fruit] && "Distribuisci la frutta sulla crema prima di servirla."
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

  def build("crema-legumi", p) do
    dish(["Crema di #{p.legume}", p[:lemon], p[:carrot], p[:bread]], [
      "Sgocciola i legumi già cotti e pronti da mangiare. Schiacciali con una forchetta e incorpora poca acqua fino a ottenere una crema densa.",
      season(p),
      p[:carrot] && "Lava e spunta le carote. Tagliale a bastoncini da intingere nella crema.",
      p[:bread] && "Ricava delle strisce di pane e servile con la crema."
    ])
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

  def build("french-toast", p) do
    dish(["French toast di #{p.sweet_bread}", "banana", p[:nuts]], [
      "Pesa la polpa di banana. Tagliane metà a fettine, schiaccia il resto e diluiscilo con la bevanda di #{p.drink}.",
      "Passa brevemente le fette di pane nel composto sui due lati. Scalda una padella antiaderente.",
      p[:oil] && "Distribuisci l’olio in un velo sottile.",
      "Dora le fette su entrambi i lati a fuoco medio. Scalda la banana a fettine con la crema rimasta e servila sul pane.",
      p[:nuts] && "Guarnisci con le #{p.nuts} tritate."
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

  def build("frutta-croccante", p) do
    crunchy = p[:nuts] || p[:cashews]

    dish(["Coppa di #{p[:fruit] || p[:puree]}", p[:cereal] || p[:biscuit], crunchy], [
      fruit_base(p),
      p[:fruit] && "Distribuisci la frutta rimasta sulla base morbida.",
      crunchy &&
        "Trita grossolanamente una porzione di #{crunchy} e spargi la granella sulla frutta.",
      p[:cereal] && "Aggiungi i cereali solo al momento di servire per mantenerli croccanti.",
      p[:biscuit] && "Spezza i biscotti, distribuiscili sulla coppa e servi subito."
    ])
  end

  def build("frutta-yogurt", p) do
    dish([p.yogurt, p.fruit, p[:nuts]], [
      fruit(p.fruit),
      "Metti da parte qualche pezzo di frutta. Alterna il resto alla base di soia in un bicchiere e guarnisci con la frutta tenuta da parte.",
      p[:nuts] && "Trita le #{p.nuts} e distribuiscile in superficie."
    ])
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

  def build("mix-frutta", p) do
    crunchy = p[:nuts] || p[:cashews] || p[:roasted_soy]

    dish(["Mix di #{crunchy}", p[:dried_fruit], p[:chocolate]], [
      if(p[:roasted_soy],
        do: "Versa la soia già tostata e salata in una ciotolina.",
        else: "Pesa una porzione di #{crunchy} e spezza a metà i pezzi più grandi."
      ),
      p[:dried_fruit] && "Taglia a pezzetti la frutta essiccata.",
      p[:chocolate] && "Spezzetta il cioccolato fondente con un coltello.",
      "Riunisci gli ingredienti in una ciotolina e mescola."
    ])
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

  def build("porridge", p) do
    liquid =
      if p[:drink],
        do: "la bevanda di #{p.drink}",
        else: "circa 3,5 ml di acqua per grammo di fiocchi"

    dish(
      [
        "porridge",
        p[:drink] && "bevanda di #{p.drink}",
        p[:fruit] || p[:puree] || p[:dates],
        p[:peanut] || p[:nut_spread] || p[:nuts]
      ],
      [
        fruit(p[:fruit]),
        "Tosta brevemente i fiocchi in un pentolino. Unisci #{liquid}.",
        p[:dates] &&
          "Controlla che i datteri siano denocciolati, tagliali a pezzetti e uniscili ai fiocchi per farli ammorbidire.",
        p[:fruit] && "Aggiungi metà della frutta per addolcire la base.",
        "Cuoci dolcemente secondo la confezione, mescolando finché i fiocchi sono morbidi. Se si asciugano troppo aggiungi poca acqua.",
        p[:puree] && "A fuoco spento incorpora la #{p.puree}.",
        p[:peanut] &&
          "Stempera la crema di arachidi in un cucchiaio di porridge caldo e incorporala.",
        p[:nut_spread] &&
          "Stempera la #{p.nut_spread} in un cucchiaio di porridge caldo e incorporala.",
        p[:fruit] && "Completa con la frutta rimasta.",
        p[:nuts] &&
          "Trita grossolanamente le #{p.nuts}. Tosta la granella in un padellino asciutto e distribuiscila sul porridge."
      ]
    )
  end

  def build("saraceno", p) do
    title =
      if p[:fruit],
        do: "Porridge di grano saraceno con #{p.fruit}",
        else: "Porridge di grano saraceno"

    dish([title, p[:nuts], p[:cocoa]], [
      "Sciacqua i chicchi di grano saraceno e cuocili in acqua seguendo i tempi in etichetta. Tieni da parte un po’ dell’acqua prima di scolarli.",
      p[:fruit] && fruit_base(p),
      p[:drink] && "Scalda la bevanda di #{p.drink} insieme ai chicchi cotti.",
      p[:cocoa] && "Sciogli il cacao in poca acqua di cottura e incorporalo al grano saraceno.",
      if(p[:fruit],
        do:
          "Unisci la polpa di frutta ai chicchi. Scalda mescolando finché il fondo diventa cremoso. Regola la densità con poca acqua di cottura.",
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
      p[:orange_juice] && "Accompagna lo spuntino con #{juice(p.orange_juice)}."
    ])
  end

  def build("tofu-strapazzato", p) do
    dish(["#{p.tofu} strapazzato", p.tomato, p.bread], [
      "Lava e dimezza i pomodorini. Falli ammorbidire coperti in una padella antiaderente con poca acqua e schiacciane alcuni.",
      "Tampona il tofu, sbriciolalo nel fondo e cuocilo secondo le istruzioni della confezione, finché il liquido si restringe.",
      "Tosta il pane e coprilo con il tofu caldo."
    ])
  end

  def build("yogurt", p) do
    dish([p.yogurt, p.cereal, p[:puree]], [
      "Mescola la base di soia in una ciotola fino a renderla cremosa.",
      p[:puree] && "Aggiungi la #{p.puree} a cucchiaiate, senza amalgamarla completamente.",
      "Distribuisci i cereali sulla superficie appena prima di mangiare, così restano croccanti."
    ])
  end

  defp fruit_base(%{fruit: "mela"}),
    do:
      "Lava la mela e togli il torsolo. Grattugiane metà raccogliendo il succo nella ciotola, poi taglia il resto a dadini."

  defp fruit_base(%{fruit: "banana"}),
    do: "Sbuccia la banana. Schiacciane metà sul fondo della ciotola e affetta il resto."

  defp fruit_base(%{fruit: "lamponi freschi"}),
    do:
      "Sciacqua i lamponi e asciugali delicatamente. Schiacciane metà nella ciotola per ottenere una salsa."

  defp fruit_base(%{puree: puree}),
    do: "Mescola la #{puree} e distribuiscila sul fondo di una ciotola."

  defp juice("spremuta di arancia"), do: "la spremuta di arancia"
  defp juice(label), do: "il " <> label

  defp fruit("mela"), do: "Lava la mela, elimina il torsolo e tagliala a dadini."
  defp fruit("banana"), do: "Sbuccia la banana e tagliala a rondelle."
  defp fruit("lamponi freschi"), do: "Sciacqua i lamponi e asciugali delicatamente."
  defp fruit(nil), do: nil
end
