defmodule Dispensa.Discovery.ArchiveRefusals do
  @moduledoc """
  Decisions on individual archive records, starting on 24/12/2026.
  A missing description in the archive can be resolved independently by
  a retailer. Safety, conflicting identities and table issues remain blocked.
  """

  @cards %{
    # 26/12/2026: Greek panel conflicts with the SpesaVeg verdict.
    "4056489884880" =>
      "OFF riporta latte scremato in polvere e collagene. Verificare la confezione italiana",
    # December 26: the official retailer ingredients explicitly identify fish
    # or crustaceans; the OFF name and text identify tripe.
    "80475941" => "trippa di origine animale",
    "8012666073146" => "filetto di orata",
    "8001186033204" => "filetti di branzino",
    "8012666073139" => "filetto di branzino",
    "8051827390845" => "mazzancolle tropicali",
    "8002202004185" => "totano e mazzancolle",
    "3560070823765" => "totano atlantico",
    "8001115177207" => "totano e mazzancolle",
    "8711239049471" => "mazzancolle tropicali",
    "10558676" => "la foto porta il codice 4056489496298, già in catalogo",
    # Fourth batch: claim and table read on the photos.
    "04215158" => "integratore liquido",
    "4004148024184" => "succo di pianta venduto come integratore",
    "4004148024474" => "succo di pianta venduto come integratore",
    "4004148326530" => "succo venduto come integratore",
    "8005671000269" => {:missing_name, "il nome non identifica l'alimento"},
    "5060578325993" => {:missing_name, "il nome non identifica l'alimento"},
    "5390499508169" => {:missing_name, "il nome non identifica l'alimento"},
    "7427029593215" => {:missing_name, "il nome non identifica l'alimento"},
    "8007910001686" => {:missing_name, "il nome non identifica l'alimento"},
    "4260654783681" => "pasta di curry rossa nel nome, gialla sulla foto",
    "8051886820147" =>
      "«Succo di pesche» ma la tabella è di un preparato di frutta (119 kcal, frutta 85 g per 100 g)",
    "8032754340905" => {:missing_name, "il nome non identifica l'alimento"},
    "8032680341038" => {:missing_name, "il nome non identifica l'alimento"},
    "8032680349249" => {:missing_name, "il nome non identifica l'alimento"},

    # Third batch: table read on the photo, card still not usable.
    "07371875" => {:missing_name, "nome = sola marca «Fiorentini», nessuna lista"},
    "08309044" => {:missing_name, "nome = sola marca «Petti», nessuna lista"},
    "13488815" => {:missing_name, "«Natu’» non identifica l'alimento, nessuna lista"},
    "17172305" =>
      {:missing_name, "nome = sola marca «Vemondo» (tabella per 100 ml), nessuna lista"},
    "5999104000021" =>
      "«Rice» a 9 kcal (forse konjac): alimento non identificabile, valori impossibili per riso",
    "7649989655233" =>
      {:missing_name, "«Statement» (marchio) non identifica l'alimento, nessuna lista"},
    "8017977041747" => {:missing_name, "«Bioice» non identifica l'alimento, nessuna lista"},
    "8028206031231" => {:missing_name, "«Emozionebio» non identifica l'alimento, nessuna lista"},
    "8050539300333" => {:missing_name, "«Detox» non identifica l'alimento, nessuna lista"},
    "8050539300395" => {:missing_name, "«Vitality» non identifica l'alimento, nessuna lista"},
    "8054633764077" => {:missing_name, "«Bambita» non identifica l'alimento, nessuna lista"},
    "8059300360033" => {:missing_name, "«e.go'» non identifica l'alimento, nessuna lista"},
    "57254234" => "archivio «Sciroppo di acero», foto «Sciroppo di agave»",
    "8008645016556" => "foto con carne di bovino e acciughe nella lista",
    "8050999480439" => "in archivio 52 kcal, sulla foto 218 kcal",
    "8055765875211" =>
      "pesto a 68 kcal (G 5.8): fuori scala per un pesto, anche se coincide con la foto",

    # Second batch: vegan claim read on the package, card still not usable.
    "0111111004488" =>
      "cotoletta di seitan 345 kcal P36 C39: valori da prodotto quasi secco, non da cotoletta fresca",
    "2110548006575" => "cotoletta di seitan 345 kcal P36 C39: valori da prodotto quasi secco",
    "0806802887715" => "«Green 4» non dice che alimento sia (polvere proteica al 76%)",
    "0806808281715" => "«Green 4» non dice che alimento sia (doppione)",
    "0806891538130" => "«Protein» non permette di riconoscere l'alimento",
    "0808806890722" => "crema di arachidi con sale 6 g/100 g",
    "0810027890016" => "toast all'aglio 166 kcal C17: valori per porzione",
    "0834633000591" => "muffin 140 kcal: valori per porzione",
    "07835667" => "hummus 499 kcal P14 C43 G27: valori da preparato secco, non da hummus",
    "2041100002424" => "cracker 309 kcal C33: troppo bassi per un prodotto secco",
    "3024007824411" => "tarallini di frumento con proteine 1,6 g",
    "4004148024450" =>
      "integratore al carciofo registrato come «Carciofo» (confondibile con l'ortaggio)",
    "4009831402546" => "brodo in polvere con sale 1 g",
    "7006753663045" => "brodo vegetale 177 kcal con sale 2,2 g: sale fuori scala",
    "8006755220023" => "brodo vegetale 177 kcal con sale 2,2 g: sale fuori scala",
    "8006755220061" => "brodo granulare con sale 2,2 g",
    "8003144151395" => "dado vegetale con sale 4,9 g",
    "8006755960035" => "dado al curry con sale 0",
    "4250424130548" => "pastiglie ai fiori di Bach",
    "4260282010005" => "«MXT Energy» non riconoscibile (polvere di carboidrati)",
    "5034795001824" => "«German style affumicato» non dice che è un formaggio vegetale",
    "5060751080046" => "pera liofilizzata con C100 più fibre 21: somma impossibile",
    "5208056074074" => "snack dolce alla cannella con sale 3,66 g",
    "80003629" => "polvere proteica 130 kcal P20: valori per porzione",
    "8001563005183" => "«DietoLinea Fibraplus» non dice che alimento sia",
    "8002480003825" => "pangrattato secco 254 kcal C48: valori da pane fresco",
    "8003440185445" => "fette biscottate 215 kcal C25: troppo bassi",
    "8003486260014" => "«Dolce Benessere con proteine» non dice che alimento sia",
    "8003486260021" => "«Dolce Benessere con proteine» non dice che alimento sia",
    "8004763016287" => "risotto secco con proteine 0,05 g",
    "8005028136146" => "liquirizia 152 kcal P12 C26: impossibile per caramelle di liquirizia",
    "8007197110019" =>
      "sfoglie croccanti di farro 281 kcal C36: troppo bassi per un prodotto secco",
    "8012609011075" => "hummus con sale 4 g",
    "8016323031388" => "tofu 53 kcal P5,7: meno della metà di un tofu normale",
    "8016323031517" => "«Soiaveg» non dice che alimento sia",
    "8016323031531" => "«Risoveg» non dice che alimento sia",
    "8016323040410" => "«Veggirelline» non dice che alimento sia",
    "8018072002305" => "«Grano saraceno e cannella» non dice che sono biscotti",
    "8018072003494" => "«5 Cereali» non dice che alimento sia",
    "8021228902688" => "pasta secca di lenticchie 259 kcal",
    "8031771001400" =>
      "in archivio «Olive taggiashe», in foto focaccina alle olive (485 kcal, C60)",
    "8050450580838" => "fette biscottate con P17 + C75 + G5.6: proteine non plausibili",
    "8051827720093" => "in archivio penne di grano saraceno, in foto di grano monococco",
    "8053259601124" => "«Luce canapa» non fa capire che alimento sia",
    "8053303550637" =>
      "solo nome del biscottificio e confezione mista: alimento non riconoscibile",
    "8056370640492" => "cioccolato 83% con sale 2.6 g, fuori scala",
    "8057094340637" => "tarallini secchi a 377 kcal con C44: valori troppo bassi",
    "8057094340668" => "tarallini secchi a 362 kcal con C45: valori troppo bassi",
    "8057094341214" => "tarallini secchi a 330 kcal con C46: valori troppo bassi",
    "8057717890211" => "in archivio «Mari Sacchi», in foto Fettarrosto",
    "8057741680239" => "treccine di sfoglia con sale 5.47 g (uguale alle proteine)",
    "8057741680376" => "ventaglietti di sfoglia con C10.6 e G65: impossibile",
    "8057741684497" => "crackers a 220 kcal, impossibile",
    "8057741687382" => "crackers a 224 kcal con C8.7, impossibile",
    "8058983460696" => "«Soiaveg» non fa capire che alimento sia",
    "9416892219122" =>
      "preparato in busta (128 g) con valori del prodotto ricostituito (113 kcal)",

    # First batch.
    "20634629" => "anche la tabella in foto supera 100 g",
    "8008021101319" => "ceci: proteine e carboidrati superano 100 g",
    "8716900559679" => "alimento medico per nutrizione enterale",
    "9066001504603" => "bevanda di una marca di siero di latte",
    "20066741" => "nome di un cioccolatino, lista di un dessert al cocco",
    "20007492" => "nome di un cioccolato, lista di uno sciroppo d'acero",
    "4056489978084" => "nome e lista non identificano l'alimento",
    "17562355" => {:missing_name, "il nome non identifica l'alimento"},
    "80854708" => {:missing_name, "il nome non identifica l'alimento"},
    "7003406007355" => {:missing_name, "il nome non identifica l'alimento"},
    "4032277006832" => {:missing_name, "il nome non identifica l'alimento"},
    "8719324246019" => {:missing_name, "il nome non identifica l'alimento"},
    "00000351" => {:missing_name, "il nome non identifica l'alimento"},
    "8057014611144" => {:missing_name, "il nome non identifica l'alimento"},
    "8008698043233" => "il nome è un pezzo della lista ingredienti",
    "8003712008281" => "semi di girasole e lino nel nome, altri semi nella lista",
    "5391512394387" => "miele nel nome e favo nella lista",
    "0810143510799" => "biscotto con 59 g di proteine e nessun grasso",
    "8057829682728" => "mandorlato con 49 g di proteine",
    "8050450581675" => "gallette di riso integrale con 0,8 g di proteine",
    "8002234514041" => "scorzette candite con 17 g di grassi",
    "8003712009769" => "non si capisce se sia una bevanda o un cereale",
    "00000409" => "zenzero in polvere venduto a peso con base in millilitri",
    "2050000311307" => "hummus con 499 kcal",
    "3560070820115" => "nome del solo frutto, lista di un prodotto ai cereali",
    "8000454900026" => "il nome è la marca",
    "8003802013515" => {:missing_name, "il nome non identifica l'alimento"},
    "8008703010540" => "soia ristrutturata con i valori di un isolato",
    "8016979518318" => "lenticchie lessate con carboidrati e fibre incompatibili",
    "8017977042782" => "bevanda di quinoa e riso espressa in grammi",
    "8018699017553" => "il nome è una categoria di negozio",
    "8031514000011" => "tarallo con 22 g di carboidrati",
    "8032605020987" => {:missing_name, "il nome non identifica l'alimento"},
    "8032706672177" => "farina con 3 g di proteine",
    "8034013699045" => {:missing_name, "il nome non identifica l'alimento"},
    "8034094570509" => {:missing_name, "il nome non identifica l'alimento"},
    "8028169203164" => {:missing_name, "il nome non identifica l'alimento"},
    "8052469730495" => "limone con 15 g di grassi",
    "8053046000857" => "riso con 2,3 g di proteine",
    "8057681772285" => "fagioli con 0,8 g di carboidrati",
    "8711200317097" => "dado con i valori del brodo pronto"
  }

  @doc "Reason of the refusal, or nil."
  def reason(code) do
    case @cards[code] do
      {:missing_name, note} -> note
      other -> other
    end
  end

  # Reopen only the identity question. Suitability and nutrition are checked
  # separately on the original listing, never inferred from this exemption.
  def retail_reason(code, _) when not is_map_key(@cards, code), do: nil

  def retail_reason(code, row) do
    sale = if is_binary(row["sales_name"]), do: String.trim(row["sales_name"]), else: ""

    panel =
      if is_binary(row["ingredients"]),
        do: Dispensa.Discovery.ArchiveRecovery.without_traces(row["ingredients"]),
        else: ""

    resolved =
      match?({:missing_name, _}, @cards[code]) and
        row["dataset"] not in [nil, ""] and row["external_id"] not in [nil, ""] and
        sale =~ ~r/\p{L}{3}/u and sale != row["brand"] and
        not (sale =~ ~r/^(?:vedere etichetta|prodotto alimentare|altro)$/iu) and
        panel =~ ~r/\p{L}{3}/u and not (panel =~ ~r/^vedere etichetta/iu) and
        row["ingredients_checked"] != false and is_nil(row["panel_source"])

    unless resolved, do: reason(code)
  end

  def codes, do: Map.keys(@cards)
end
