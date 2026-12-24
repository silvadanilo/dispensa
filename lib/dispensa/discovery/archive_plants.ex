defmodule Dispensa.Discovery.ArchivePlants do
  @moduledoc """
  Recognise a food made of one plant from its whole name: "Semi di lino",
  "Farina di carote", "Mango essiccato". Every word must be known, so a
  flavour, a filling or a second ingredient is enough to say no.
  """

  @plants ~w(
    ceci cece lenticchie lenticchia fagioli fagiolini piselli borlotti cannellini corona fave lupini soia edamame cicerchie azuki adzuki mung
    riso avena orzo farro frumento grano segale mais miglio quinoa amaranto teff sorgo saraceno kamut khorasan bulgur monococco dicocco spelta grano timilia cappelli
    mandorle mandorla nocciole nocciola noci noce anacardi anacardo pistacchi pistacchio arachidi arachide pinoli macadamia pecan castagne castagna marroni cocco brasile
    lino chia sesamo girasole zucca canapa papavero psillio cumino
    mele mela pere pera banane banana fragole fragola lamponi lampone mirtilli mirtillo more mora ribes albicocche albicocca pesche pesca prugne prugna ciliegie ciliegia
    ananas mango papaya avocado kiwi melograno melagrana uva uvetta sultanina fichi fico datteri dattero goji arance arancia limoni limone mandarini clementine pompelmo cachi anguria melone maracuja jackfruit carruba carrube baobab acai aronia amarene
    pomodori pomodoro pomodorini datterini ciliegini datterino ciliegino carote carota zucchine zucchina melanzane peperoni peperone broccoli cavolfiore cavolfiori cavolo cavoli spinaci bieta bietole cicoria catalogna scarola lattuga rucola iceberg radicchio finocchi finocchio sedano
    porri cipolle cipolla cipolline aglio asparagi carciofi patate patata barbabietola barbabietole rape topinambur batata manioca verza taccole friarielli cetrioli funghi champignon porcini
    basilico prezzemolo rosmarino origano salvia menta alloro timo curcuma zenzero cannella pepe paprika peperoncino coriandolo cardamomo anice noce curry zafferano vaniglia
    spirulina nori wakame kombu kelp dulse clorella
    almonds almond hazelnuts cashews cashew peanuts peanut walnuts pistachio dates oat oats rice chickpeas lentils
  )
  @forms ~w(
    farina farine fiocchi semi seme semola crusca germe granella scaglie chicchi grani polvere amido fecola
    crema burro pasta purea polpa passata succo olio latte bevanda butter flour flakes
    gallette fusilli penne spaghetti sedanini maccheroni caserecce rigatoni tagliatelle chips cimette rondelle fette cubetti rosette foglie foglia spicchi bastoncini cuori insalata julienne
  )
  @qualities ~w(
    bio biologico biologica biologici biologiche italiano italiana italiani italiane siciliano siciliana sicilia puglia toscana piemonte igp dop
    puro pura puri pure crudo cruda crudi crude raw organic naturale naturali natural intero intera interi intere integrale integrali
    secco secca secchi secche essiccato essiccata essiccati essiccate disidratato disidratata disidratati disidratate liofilizzato liofilizzata liofilizzati liofilizzate crioessiccato crioessiccata
    tostato tostata tostati tostate sgusciato sgusciata sgusciati sgusciate pelato pelata pelati pelate denocciolati denocciolate decorticato decorticata decorticati decorticate perlato spezzati spezzate macinato macinata macinati macinate affettate affettati grattugiato tritato tritata
    fresco fresca freschi fresche surgelato surgelata surgelati surgelate vapore cotto cotta cotti cotte lessati lessate grigliati grigliate
    rosso rossa rossi rosse verde verdi nero nera neri nere bianco bianca bianchi bianche giallo gialla gialli gialle dolce dolci piccoli piccole grandi giganti fine fini extrafini novelli tenero duro bramata basmati arborio carnaroli venere parboiled jasmine thai ribe roma
    vergine extravergine spremuto freddo soffiato soffiata soffiati biologically whole roasted creamy crunchy granny golden smith gala fuji medjoul deglet nour
  )
  @links ~w(di d da de del della dei delle degli in a al e of la il le i gli)

  @words MapSet.new(@plants ++ @forms ++ @qualities ++ @links)
  @plant_words MapSet.new(@plants)

  def named?(name) when is_binary(name) do
    words =
      name
      |> String.downcase()
      |> String.replace("’", "'")
      |> String.replace(~r/\b\d+(?:[.,]\d+)?\s*(?:%|kg|g|gr|ml|l)?(?=\s|$|\))/u, " ")
      |> String.split(~r/[^\p{L}]+/u, trim: true)

    foods = Enum.count(words, &MapSet.member?(@plant_words, &1))

    whole?(name) and foods in 1..3 and Enum.all?(words, &MapSet.member?(@words, &1)) and
      not Enum.any?(words, &(&1 in ~w(latte bevanda insalata curry))) and
      not (("burro" in words or "pasta" in words) and foods == 0)
  end

  def named?(_), do: false

  @varieties MapSet.new(
               ~w(borlotti cannellini corona saraceno khorasan monococco dicocco cappelli timilia pomodorini datterino datterini ciliegino ciliegini edamame porcini champignon oat oats)
             )
  @recipe ~r/\b(?:crema|crunchy|tagliatelle|bastoncini)\b/u
  @butter ~r/\bbutter\b/u
  @pure ~r/\b(?:100\s*%|pur[oaie]\b)/u

  @doc """
  The name alone describes the whole food, when there is no list to read. A
  cream can hold milk and two plants side by side can be flavours of
  something else: "Crema di nocciole", "Mandorla mela saraceno".
  """
  def alone?(name) when is_binary(name) do
    lower = String.downcase(name)

    plants =
      lower
      |> String.split(~r/[^\p{L}]+/u, trim: true)
      |> Enum.filter(&(&1 in @plants))
      |> Enum.uniq()

    kinds = Enum.reject(plants, &MapSet.member?(@varieties, &1))

    named?(name) and length(kinds) <= 1 and
      (lower =~ @pure or lower =~ @butter or not Regex.match?(@recipe, lower))
  end

  def alone?(_), do: false

  # "41% papaya" says nothing about the other 59%. "100% mela" is the whole food.
  defp whole?(name) do
    ~r/(\d+(?:[.,]\d+)?)\s*%|%\s*(\d+(?:[.,]\d+)?)/u
    |> Regex.scan(name)
    |> Enum.all?(fn match ->
      {share, _} = match |> List.last() |> String.replace(",", ".") |> Float.parse()
      share == 100.0
    end)
  end
end
