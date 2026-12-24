defmodule Dispensa.Discovery.ArchiveRefusals do
  @moduledoc """
  Cards that no general rule can tell apart, refused after reading them one by
  one on 24/12/2026. A refusal never depends on the OFF revision: whoever
  corrects the source has to look at the card again before removing it here.
  """

  @cards %{
    "8056459024069" => "la foto della confezione riporta altri carboidrati",
    "8011515953059" => "anche la tabella in foto è incongruente",
    "20634629" => "anche la tabella in foto supera 100 g",
    "8006440013596" => "anche la tabella in foto supera 100 g",
    "8005120226448" => "anche la tabella in foto supera 100 g",
    "8008021101319" => "ceci: proteine e carboidrati superano 100 g",
    "8716900559679" => "alimento medico per nutrizione enterale",
    "9066001504603" => "bevanda di una marca di siero di latte",
    "8018699020010" => "panettone senza glutine con farina di grano tenero nella lista",
    "20066741" => "nome di un cioccolatino, lista di un dessert al cocco",
    "20007492" => "nome di un cioccolato, lista di uno sciroppo d'acero",
    "4056489978084" => "nome e lista non identificano l'alimento",
    "17562355" => "il nome non identifica l'alimento",
    "80854708" => "il nome non identifica l'alimento",
    "7003406007355" => "il nome non identifica l'alimento",
    "4032277006832" => "il nome non identifica l'alimento",
    "8719324246019" => "il nome non identifica l'alimento",
    "00000351" => "il nome non identifica l'alimento",
    "8057014611144" => "il nome non identifica l'alimento",
    "8008698043233" => "il nome è un pezzo della lista ingredienti",
    "8003712008281" => "semi di girasole e lino nel nome, altri semi nella lista",
    "5391512394387" => "miele nel nome e favo nella lista",
    "0810143510799" => "biscotto con 59 g di proteine e nessun grasso",
    "8057829682728" => "mandorlato con 49 g di proteine",
    "8009750931048" => "frutta secca non salata con 20 g di sale",
    "8002885005615" => "spaghetti secchi con 12 g di grassi",
    "3560071267643" => "olio con 2 g di sale e 92 g di grassi",
    "8050450581675" => "gallette di riso integrale con 0,8 g di proteine",
    "8002234514041" => "scorzette candite con 17 g di grassi",
    "8003712009769" => "non si capisce se sia una bevanda o un cereale",
    "00000409" => "zenzero in polvere venduto a peso con base in millilitri",
    "2050000311307" => "hummus con 499 kcal",
    "22213570" => "nome di un tè, lista di anacardi salati",
    "3560070428144" => "succo con 1 g di sale",
    "3560070820115" => "nome del solo frutto, lista di un prodotto ai cereali",
    "8002330030780" => "vellutata con meno energia del solo olio in lista",
    "8004708012534" => "timo essiccato con i valori di quello fresco",
    "8000454900026" => "il nome è la marca",
    "8003802013515" => "il nome non identifica l'alimento",
    "8008703010540" => "soia ristrutturata con i valori di un isolato",
    "8016979518318" => "lenticchie lessate con carboidrati e fibre incompatibili",
    "8017977042782" => "bevanda di quinoa e riso espressa in grammi",
    "8018699017553" => "il nome è una categoria di negozio",
    "8031514000011" => "tarallo con 22 g di carboidrati",
    "8032605020987" => "il nome non identifica l'alimento",
    "8032706672177" => "farina con 3 g di proteine",
    "8034013699045" => "il nome non identifica l'alimento",
    "8034094570509" => "il nome non identifica l'alimento",
    "8028169203164" => "il nome non identifica l'alimento",
    "8052469730495" => "limone con 15 g di grassi",
    "8053046000857" => "riso con 2,3 g di proteine",
    "8056446330005" => "pomodori con meno energia dei loro nutrienti",
    "8057681772285" => "fagioli con 0,8 g di carboidrati",
    "8711200317097" => "dado con i valori del brodo pronto"
  }

  @doc "Reason of the refusal, or nil."
  def reason(code), do: @cards[code]
  def codes, do: Map.keys(@cards)
end
