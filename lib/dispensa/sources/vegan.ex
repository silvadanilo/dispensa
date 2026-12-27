defmodule Dispensa.Sources.Vegan do
  @moduledoc """
  A last check on the foods of a recipe of a vegan site: which of them names an
  animal food. A plain «burro», «panna» or «ricotta» is the plant one there, so
  dairy counts only when a line says it is from an animal.
  """

  @eggs ~r/\b(?:uovo|uova|album[ei]|tuorl[oi])\b/iu
  @honey ~r/\bmiele\b/iu
  @meat ~r/\b(?:carne|poll[oi]|manzo|maiale|vitello|agnello|tacchino|coniglio|prosciutto|pancetta|guanciale|salsicci[ae]|salame(?!\s+di\s+cioccolato)|mortadella|speck|bresaola|w[uü]rstel|lardo|strutto)\b/iu
  @fish ~r/\b(?:pesce|tonno|salmone|acciughe?|alici|gamber(?:i|o|etti)|vongole|cozze|calamar[io]|polpo|seppi[ae]|merluzzo|baccalà|sgombro|sardine|orata|branzino|caviale)\b/iu
  @dairy ~r/\b(?:latte\s+vaccino|latte\s+di\s+(?:mucca|capra|pecora|bufala)|latte\s+(?:intero|parzialmente\s+scremato)|burro\s+chiarificato|ghee|mozzarella\s+di\s+bufala|(?:ricotta|formaggio|yogurt)\s+di\s+(?:mucca|capra|pecora|bufala)|parmigiano\s+reggiano|grana\s+padano|pecorino\s+romano)\b/iu

  # Said of the food on the same line, it is not the animal one.
  @plant ~r/\b(?:veg|vegan\w*|vegetal[ei]|sostitu\w*|aquafaba|finto|finta|fake)\b|\bplant/iu
  # «Senza uova» names what is not there; «uova senza guscio» are eggs.
  @without ~r/\b(?:senza|non)\s+(?:\p{L}+\s+(?:e|o|né)\s+)?\p{L}+/iu
  @other_eggs ~r/uov[ao]\s+di\s+(?:lino|chia|cioccolat\w*|pasqua)|(?:sapore|gusto|tipo)\s+(?:di\s+)?uov/iu
  @other_honey ~r/miele\s+(?:di\s+)?(?:tarassaco|mel[ae]|fichi|datter\w*|agave|soffione)|(?:sciroppo|agave|malto)/iu
  # «tonno di ceci», «carne di soia», «salsiccia di seitan».
  @made_of ~r/\b(?:di|da)\s+(?:soia|seitan|tofu|tempeh|ceci|lenticchie|fagioli|piselli|legumi|melanzan\w*|carot[ae]|funghi|riso|cocco|jackfruit|anguria)\b/iu

  @doc "The first of these names that is an animal food, or nil."
  def culprit(names), do: Enum.find(names, &animal?/1)

  defp animal?(name) do
    name = String.replace(name, @without, " ")

    not (name =~ @plant) and
      ((name =~ @eggs and not (name =~ @other_eggs)) or
         (name =~ @honey and not (name =~ @other_honey)) or
         ((name =~ @meat or name =~ @fish) and not (name =~ @made_of)) or
         name =~ @dairy)
  end
end
