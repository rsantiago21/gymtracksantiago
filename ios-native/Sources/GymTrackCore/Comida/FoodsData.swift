// Alimentos con valores por 100 g. Lo escribe Tests/GymTrackCoreTests/Datos/comida.mjs desde la web
// (js/features/food/foods.js, donde dice de dónde sale cada uno): no cambiarlo a mano.
// Es texto y no una lista de Swift porque con cientos de filas el compilador tarda mucho.
extension Food {
    static let sources = [
        "Tabla de alimentos de Costa Rica (INCIENSA), redondeado",
        "Tabla de alimentos de Centroamérica (INCAP), redondeado",
        "Etiqueta del producto, en Open Food Facts",
        "Etiqueta del producto en 2017",
    ]
    // id | nombre | palabras para buscar | proteína | carbohidratos | grasa | kcal | porción | sus gramos | nota | fuente
    static let table = """
    res-magra-cocida|Bistec de res magro, cocido|carne res bistec steak beef lomo solomo magro asado plancha|30|0|6|175|1 bistec|150||
    res-magra-cruda|Bistec de res magro, crudo|carne res bistec steak beef lomo solomo magro crudo raw|22|0|4.5|130|1 bistec|200|Si lo pesás antes de cocinar|
    res-grasa-cocida|Bistec de res con grasa, cocido|carne res bistec steak beef costilla entraña ribeye grasa|26|0|15|245|1 bistec|150||
    res-molida-cocida|Carne molida de res, cocida|carne molida res ground beef picadillo hamburguesa|26|0|15|250|||85% magra|
    res-molida-cruda|Carne molida de res, cruda|carne molida res ground beef crudo raw|18.5|0|15|215|||85% magra|
    pollo-pechuga-cocida|Pechuga de pollo sin piel, cocida|pollo pechuga chicken breast plancha asado|31|0|3.6|165|1 pechuga|170||
    pollo-pechuga-cruda|Pechuga de pollo sin piel, cruda|pollo pechuga chicken breast crudo raw|22.5|0|2.6|120|||Si la pesás antes de cocinar|
    pollo-muslo-cocido|Muslo de pollo sin piel, cocido|pollo muslo contramuslo pierna chicken thigh|26|0|11|209||||
    cerdo-lomito-cocido|Lomito de cerdo, cocido|cerdo chancho lomo lomito posta pork tenderloin|26|0|3.5|143||||
    cerdo-chuleta-cocida|Chuleta de cerdo, cocida|cerdo chancho chuleta pork chop|26|0|11|210||||
    tilapia-cocida|Pescado blanco (tilapia), cocido|pescado tilapia corvina fish filete|26|0|2.7|128||||
    salmon-cocido|Salmón, cocido|salmon pescado fish|22|0|12.4|206||||
    atun-agua|Atún en agua, escurrido|atun lata tuna agua|25.5|0|0.8|116|1 lata escurrida|120||
    atun-aceite|Atún en aceite, escurrido|atun lata tuna aceite oil|29|0|8.2|198|1 lata escurrida|120||
    camarones-cocidos|Camarones, cocidos|camaron camarones shrimp mariscos|24|0.2|0.3|99||||
    huevo|Huevo entero|huevo egg cocido duro revuelto|12.6|0.7|9.5|143|1 huevo|50||
    huevo-frito|Huevo frito|huevo frito egg fried|13.6|0.8|14.8|196|1 huevo|46||
    clara|Clara de huevo|clara huevo egg white|10.9|0.7|0.2|52|1 clara|33||
    leche-entera|Leche entera|leche milk entera|3.2|4.8|3.3|61|1 vaso (250 ml)|250||
    leche-descremada|Leche descremada|leche milk descremada light skim|3.4|5|0.1|34|1 vaso (250 ml)|250||
    yogur-griego|Yogur griego natural sin grasa|yogur yogurt griego greek|10.3|3.6|0.4|59||||
    queso-mozzarella|Queso mozzarella|queso mozzarella cheese|22|2.2|22|300|1 tajada|30||
    natilla|Natilla|natilla crema agria sour cream|2.4|4.6|19|198|1 cucharada|15||
    arroz-cocido|Arroz blanco, cocido|arroz rice blanco cocido|2.7|28|0.3|130|1 taza|160||
    arroz-crudo|Arroz blanco, crudo|arroz rice blanco crudo raw|7.1|80|0.7|365|||Si lo pesás antes de cocinar|
    frijoles-negros|Frijoles negros, cocidos|frijoles negros black beans|8.9|23.7|0.5|132|1 taza|170||
    lentejas|Lentejas, cocidas|lentejas lentils|9|20|0.4|116||||
    garbanzos|Garbanzos, cocidos|garbanzos chickpeas|8.9|27.4|2.6|164||||
    tortilla-maiz|Tortilla de maíz|tortilla maiz corn|5.7|44.6|2.9|218|1 tortilla|30||
    tortilla-harina|Tortilla de harina|tortilla harina flour wrap|8.3|51.6|8|312|1 tortilla|45||
    pan-blanco|Pan blanco|pan bread blanco cuadrado|9|49|3.2|265|1 rebanada|28||
    pan-integral|Pan integral|pan bread integral whole wheat|12.4|42.7|3.5|252|1 rebanada|32||
    avena|Avena en hojuelas, cruda|avena oats oatmeal hojuelas|13.2|67.7|6.5|379|1/2 taza|40||
    pasta-cocida|Pasta, cocida|pasta espagueti macarrones fideos spaghetti|5.8|30.9|0.9|158|1 taza|140||
    papa-cocida|Papa, cocida|papa patata potato hervida|1.9|20|0.1|87||||
    camote|Camote, horneado|camote batata sweet potato|2|20.7|0.2|90||||
    platano-maduro|Plátano maduro, cocido u horneado|platano maduro plantain|0.8|31|0.2|116||||
    banano|Banano|banano banana guineo|1.1|22.8|0.3|89|1 banano|118||
    manzana|Manzana|manzana apple|0.3|13.8|0.2|52|1 manzana|180||
    papaya|Papaya|papaya|0.5|10.8|0.3|43||||
    pina|Piña|pina pineapple|0.5|13.1|0.1|50||||
    aguacate|Aguacate|aguacate avocado palta|2|8.5|14.7|160||||
    brocoli|Brócoli, cocido|brocoli broccoli verdura|2.4|7.2|0.4|35||||
    tomate|Tomate|tomate tomato ensalada|0.9|3.9|0.2|18||||
    vegetales-mixtos|Vegetales mixtos, cocidos|vegetales verduras mixtos ensalada zanahoria vainica|2.9|13.1|0.2|65||||
    mantequilla-mani|Mantequilla de maní|mantequilla mani peanut butter|25|20|50|588|1 cucharada|16||
    mani|Maní|mani cacahuate peanuts|25.8|16|49|567||||
    almendras|Almendras|almendras almonds|21|22|50|579||||
    aceite|Aceite (cualquiera)|aceite oil oliva|0|0|100|884|1 cucharada|14||
    pejibaye|Pejibaye, cocido|pejibaye pejivalle peach palm|1.7|34|3.4|173|||Promedio de 4 variedades, solo la pulpa|0
    queso-fresco|Queso fresco blanco|queso tierno turrialba blanco fresco cheese|17.5|3.3|20.1|264|1 tajada|30||1
    cuajada|Queso tipo cuajada|cuajada queso cheese|18.7|5.4|15.4|236||||1
    requeson|Requesón|requeson queso ricotta|12.3|10|3|118||||1
    tortilla-casera|Tortilla de maíz casera|tortilla maiz palmeada artesanal corn|4.8|43.8|0.7|201||||0
    masa-maiz|Masa de maíz, fresca|masa maiz corn dough|3.4|28.8|0.7|135||||0
    harina-maiz|Harina de maíz, seca|harina maiz masarrica maseca corn flour masa|9.7|78.4|3.8|387||||0
    yuca-cocida|Yuca, cocida|yuca cassava mandioca|0.5|27.9|0.1|115||||0
    tiquizque|Tiquizque, cocido|tiquizque tiquisque|1.3|23.2|0.1|99||||0
    name-cocido|Ñame, cocido|name yam|2.3|19.9|0.1|90||||0
    malanga|Malanga, cocida|malanga taro nampi|1.5|25.6|0.1|111||||0
    guineo-cuadrado|Guineo cuadrado verde, crudo|guineo cuadrado verde banano|1.3|37.6|0.2|157||||0
    guineo-negro|Guineo negro verde, crudo|guineo negro verde banano|1.5|24|0.1|103||||0
    platano-verde|Plátano verde, crudo|platano verde plantain patacon raw|0.9|38.6|0.2|160||||0
    tacaco|Tacaco, crudo|tacaco|1.8|15.9|0.2|73||||0
    chicasquil|Chicasquil, hojas crudas|chicasquil hojas|6.8|14.1|1.7|99||||0
    arracache|Arracache, crudo|arracache arracacha|0.8|26.7|0.4|113||||1
    chayote|Chayote, cocido|chayote|0.6|5.1|0.5|24||||
    ayote-sazon|Ayote sazón, cocido|ayote calabaza zapallo pumpkin maduro|0.7|4.9|0.1|20||||
    ayote-tierno|Ayote tierno, crudo|ayote tierno calabacin squash|1.2|3.4|0.2|16||||
    palmito|Palmito, en lata|palmito hearts of palm|2.5|4.6|0.6|28||||
    elote|Elote amarillo, cocido|elote maiz dulce corn mazorca|3.4|21|1.5|96||||
    cas|Cas|cas guayaba acida|1.2|15.4|0.8|74||||0
    mamon-chino|Mamón chino|mamon chino rambutan|0.8|17.4|0.3|76||||0
    yuplon|Yuplón|yuplon yumplon|0.5|14.6|0.2|62||||0
    mora|Mora|mora moras blackberry|1.3|13.7|1.6|74||||0
    chicharron-cerdo|Chicharrón de cerdo, frito|chicharron chicharrones cerdo chancho pork|20.8|16.8|56.1|660|||Cambia mucho según la grasa|1
    mondongo|Mondongo, crudo|mondongo panza tripe res|14|1.4|2.7|90||||1
    lengua-res|Lengua de res, cocida|lengua res beef tongue|19.3|0|22.3|284||||1
    pollo-asado-piel|Pollo asado, con piel|pollo entero asado horneado rostizado piel chicken roasted|27.3|0|13.6|239||||1
    pollo-frito-piel|Pollo frito, con piel|pollo frito piel chicken fried|28.6|3.2|14.9|269||||1
    pollo-pechuga-frita|Pechuga de pollo sin piel, frita|pollo pechuga chicken breast fried|33.4|0.5|4.7|187|1 pechuga|170||1
    pollo-pierna-cocida|Pierna de pollo sin piel, cocida|pollo pierna muslo drumstick chicken leg|26.3|0|8.1|185||||1
    pollo-alas-asadas|Alas de pollo con piel, asadas|pollo alas alitas wings chicken|23.8|0|16.9|254||||
    pollo-alas-fritas|Alas de pollo con piel, fritas|pollo alas alitas wings chicken fried|26.1|2.4|22.2|321||||1
    pollo-higado|Hígado de pollo, cocido|higado pollo higaditos liver|24.5|0.9|6.5|167||||
    pollo-molleja|Molleja de pollo, cocida|molleja mollejas pollo gizzard|30.4|0|2.7|146||||1
    pavo-pechuga|Pechuga de pavo, asada|pavo pechuga turkey breast|30.1|0|2.1|147||||
    res-higado|Hígado de res, frito|higado res beef liver|26.5|5.2|4.7|175||||
    cerdo-posta|Posta de cerdo magra, cocida|cerdo chancho posta magra pork|28.6|0|9.6|209||||1
    cerdo-costilla|Costilla de cerdo, asada|cerdo chancho costilla costillas ribs pork|24.3|0|29.6|370||||1
    cerdo-molida|Carne molida de cerdo, cocida|carne molida cerdo chancho ground pork|25.7|0|20.8|297||||
    tocineta|Tocineta, frita|tocineta tocino bacon|33.9|1.7|35.1|468||||
    jamon-cerdo|Jamón de cerdo|jamon cerdo ham|16.6|3.6|8.8|164||||
    jamon-pavo|Jamón de pavo|jamon pavo turkey ham|18.7|0.5|7.2|147||||1
    jamon-pavo-light|Jamón de pavo bajo en grasa|jamon pavo light turkey ham|20.9|1.3|0.7|95||||1
    mortadela|Mortadela|mortadela mortadella|16.4|3.1|25.4|311||||
    salchicha|Salchicha de res y cerdo|salchicha salchichas hot dog sausage|11.5|1.7|27.6|305||||1
    salchicha-pollo|Salchicha de pollo|salchicha salchichas pollo hot dog sausage chicken|12.9|6.8|19.5|257||||1
    salchichon|Salchichón|salchichon embutido|15.2|5.5|24.6|308||||1
    chorizo|Chorizo de cerdo, crudo|chorizo cerdo sausage raw|13.6|3.8|25.1|296||||
    salami|Salami|salami salame|21.1|0.7|31.6|378||||
    corvina|Corvina, cocida|corvina pescado fish sea bass filete|23.6|0|2.6|124||||
    pargo|Pargo, cocido|pargo pescado fish snapper filete|26.3|0|1.7|128||||
    trucha|Trucha, cocida|trucha pescado fish trout|23.8|0|7.4|168||||
    atun-fresco|Atún fresco, cocido|atun fresco pescado tuna|29.2|0|0.6|130||||
    sardina-aceite|Sardinas en aceite, escurridas|sardina sardinas lata aceite sardines|24.6|0|11.5|208||||1
    sardina-tomate|Sardinas en tomate|sardina sardinas lata tomate sardines|20.9|0.7|10.5|186||||1
    calamar|Calamares, fritos|calamar calamares squid mariscos|17.9|7.8|7.5|175||||
    pulpo|Pulpo, cocido|pulpo octopus mariscos|29.8|4.4|2.1|164||||
    mejillones|Mejillones, cocidos|mejillon mejillones mussels mariscos|23.8|7.4|4.5|172||||
    huevo-codorniz|Huevo de codorniz, crudo|huevo codorniz quail egg|13.1|0.4|11.1|158||||1
    yema|Yema de huevo|yema huevo egg yolk|15.9|3.6|26.5|322||||1
    leche-semi|Leche semidescremada (2% grasa)|leche milk semidescremada 2%|3.3|4.8|2|50|1 vaso (250 ml)|250||
    leche-chocolate|Leche con chocolate|leche chocolate cocoa chocoleche chocolate milk|3.5|10.6|2.3|77|1 vaso (250 ml)|250||1
    leche-soya|Leche de soya|leche soya soja soy milk|4.5|4.9|1.9|52|1 vaso (250 ml)|250||1
    leche-polvo|Leche entera en polvo|leche polvo powdered milk|26.3|38.4|26.7|496||||1
    leche-condensada|Leche condensada|leche condensada condensed milk|7.9|54.4|8.7|321||||1
    leche-evaporada|Leche evaporada|leche evaporada evaporated milk|6.8|10|7.6|134||||1
    yogur-natural|Yogur natural entero|yogur yogurt natural|3.5|4.7|3.3|61||||
    yogur-griego-entero|Yogur griego natural entero|yogur yogurt griego greek|9|4|5|97||||
    yogur-frutas|Yogur de frutas, bajo en grasa|yogur yogurt frutas fresa fruit|4|18.6|1.2|99||||1
    queso-amarillo|Queso amarillo en rodajas|queso amarillo americano american cheese|22.2|1.6|31.3|375||||1
    queso-cheddar|Queso cheddar|queso cheddar cheese|22.9|3.4|33.3|403||||
    queso-gouda|Queso gouda|queso gouda cheese|24.9|2.2|27.4|356||||
    queso-crema|Queso crema|queso crema cream cheese philadelphia|6.2|5.5|34.4|350||||
    queso-cottage|Queso cottage (2% grasa)|queso cottage cheese|10.4|4.8|2.3|81||||
    queso-parmesano|Queso parmesano, rallado|queso parmesano parmesan cheese|28.4|13.9|27.8|420||||
    crema-dulce|Crema dulce, espesa|crema dulce cream|2.1|2.8|37|345||||1
    arroz-precocido|Arroz precocido, cocido|arroz precocido rice parboiled|3.4|38.7|0.3|171||||0
    quinoa|Quinoa, cocida|quinoa quinua|4.4|21.3|1.9|120||||
    avena-cocida|Avena cocida en agua|avena oatmeal cocida mosh|2.5|12|1.5|71||||
    granola|Granola casera|granola cereal|13.7|53.9|24.3|489||||
    frijoles-rojos|Frijoles rojos, cocidos|frijoles rojos kidney red beans|8.7|22.8|0.5|127||||
    frijoles-pintos|Frijoles pintos, cocidos|frijoles pintos pinto beans|9|26.2|0.7|143||||
    frijoles-blancos|Frijoles blancos, cocidos|frijoles blancos white beans|9.7|25.1|0.4|139||||
    frijoles-molidos|Frijoles molidos, en lata|frijoles molidos refritos refried beans|5|13.6|2|90||||
    arvejas-secas|Arvejas partidas, cocidas|arvejas guisantes split peas|8.3|21.1|0.4|118||||
    petit-pois|Petit pois, cocidos|petit pois petipoas arvejas verdes green peas|5.4|15.6|0.2|84||||
    soya-cocida|Soya en grano, cocida|soya soja soybeans|18.2|8.4|9|172||||
    tofu|Tofu firme|tofu soya|9|2.9|4.2|78||||
    hummus|Hummus|hummus garbanzo|7.8|15|17.8|237||||
    pan-frances|Pan francés de panadería|pan frances baguette bread bollo|11.6|67.6|2.1|336||||0
    pan-dulce|Pan dulce|pan dulce bread sweet|10.8|52.8|7.5|322||||0
    pan-hamburguesa|Pan de hamburguesa o de hot dog|pan hamburguesa perro hot dog bun bread|9.8|50.1|3.9|279||||
    pan-pita|Pan pita|pan pita bread|9.1|55.7|1.2|275||||
    bagel|Bagel|bagel pan|10.6|52.4|1.3|264||||
    croissant|Croissant|croissant cachito pan|8.2|45.8|21|406||||
    harina-trigo|Harina de trigo|harina trigo flour|10.3|76.3|1|364||||
    pancakes|Pancakes|pancake panqueque panqueques|5.2|37.8|6.8|233||||
    papa-horno|Papa al horno, con cáscara|papa patata potato asada horno baked|2.5|21.2|0.1|93||||
    papa-pure|Puré de papa|papa pure mashed potato|2|16.9|4.2|113||||
    papas-fritas|Papas fritas, de restaurante|papa papas fritas french fries|3.4|41.4|14.7|312||||
    naranja|Naranja|naranja orange|0.9|11.8|0.1|47||||
    mandarina|Mandarina|mandarina tangerine|0.8|13.3|0.3|53||||
    limon|Limón|limon lime|0.7|10.5|0.2|30||||
    toronja|Toronja|toronja grapefruit|0.6|8.1|0.1|32||||
    sandia|Sandía|sandia watermelon|0.6|7.6|0.2|30||||
    melon|Melón|melon cantaloupe|0.8|8.2|0.2|34||||
    fresa|Fresas|fresa fresas strawberry strawberries|0.7|7.7|0.3|32||||
    uva|Uvas|uva uvas grapes|0.7|18.1|0.2|69||||
    pera|Pera|pera pear|0.4|15.2|0.1|57||||
    melocoton|Melocotón|melocoton durazno peach|0.9|9.5|0.3|39||||
    ciruela|Ciruela|ciruela plum|0.7|11.4|0.3|46||||
    kiwi|Kiwi|kiwi|1.1|14.7|0.5|61||||
    guayaba|Guayaba|guayaba guava|2.6|14.3|1|68||||
    maracuya|Maracuyá|maracuya passion fruit|2.2|23.4|0.7|97||||
    guanabana|Guanábana|guanabana soursop|1|16.8|0.3|66||||
    carambola|Carambola|carambola star fruit|1|6.7|0.3|31||||
    nispero|Níspero (chico zapote)|nispero chico zapote sapodilla|0.4|20|1.1|83||||
    cereza|Cerezas|cereza cerezas cherry cherries|1.1|16|0.2|63||||
    arandano|Arándanos|arandano arandanos blueberry blueberries|0.7|14.5|0.3|57||||
    frambuesa|Frambuesas|frambuesa frambuesas raspberry|1.2|11.9|0.7|52||||
    coco|Coco, pulpa|coco coconut|3.3|15.2|33.5|354||||
    agua-pipa|Agua de pipa|agua pipa coco coconut water|0.7|3.7|0.2|19|1 vaso (250 ml)|250||
    pasas|Pasas|pasas uva pasa raisins|3.3|79.3|0.3|299||||
    datiles|Dátiles|datil datiles dates|2.5|75|0.4|282||||
    ciruela-pasa|Ciruelas pasas|ciruela pasa prunes|2.2|63.9|0.4|240||||
    jugo-naranja|Jugo de naranja natural|jugo naranja orange juice|0.7|10.4|0.2|45|1 vaso (250 ml)|250||
    jugo-pina|Jugo de piña, sin azúcar|jugo pina pineapple juice|0.4|12.9|0.1|53|1 vaso (250 ml)|250||
    jugo-limon|Jugo de limón|jugo limon lime juice|0.4|8.4|0.1|25||||
    lechuga|Lechuga|lechuga lettuce ensalada|0.9|3|0.1|14||||
    repollo|Repollo, crudo|repollo cabbage ensalada|1.3|5.8|0.1|25||||
    zanahoria|Zanahoria, cruda|zanahoria carrot|0.9|9.6|0.2|41||||
    vainica|Vainica, cocida|vainica vainicas green beans|1.9|7.9|0.3|35||||
    coliflor|Coliflor, cruda|coliflor cauliflower|1.9|5|0.3|25||||
    cebolla|Cebolla|cebolla onion|1.1|9.3|0.1|40||||
    chile-dulce|Chile dulce verde|chile dulce pimiento bell pepper|0.9|4.6|0.2|20||||
    espinaca|Espinaca, cruda|espinaca spinach|2.9|3.6|0.4|23||||
    espinaca-cocida|Espinaca, cocida|espinaca spinach|3|3.8|0.3|23||||
    acelga|Acelga, cocida|acelga chard|1.9|4.1|0.1|20||||1
    zucchini|Zucchini, cocido|zucchini calabacin|1.1|2.7|0.4|15||||
    berenjena|Berenjena, cocida|berenjena eggplant|0.8|8.7|0.2|35||||
    remolacha|Remolacha, cocida|remolacha beets|1.7|10|0.2|44||||
    apio|Apio|apio celery|0.7|3|0.2|14||||
    hongos|Hongos, crudos|hongo hongos champinones mushrooms|3.1|3.3|0.3|22||||
    maranon|Semillas de marañón|maranon cashew semilla|18.2|30.2|43.8|553||||
    nueces|Nueces|nuez nueces walnut walnuts|15.2|13.7|65.2|654||||
    pistachos|Pistachos|pistacho pistachos pistachio|20.2|27.2|45.3|560||||
    macadamia|Macadamia|macadamia nuez|7.8|13.4|76.1|718||||
    semilla-girasol|Semillas de girasol|semilla girasol sunflower seeds|20.8|20|51.5|584||||
    semilla-ayote|Semillas de ayote|semilla ayote pepitas pumpkin seeds|24.5|17.8|45.9|541||||1
    ajonjoli|Ajonjolí|ajonjoli sesamo sesame semilla|17.7|23.5|49.7|573||||1
    chia|Chía|chia semilla seeds|16.5|42.1|30.7|486||||
    linaza|Linaza|linaza flaxseed semilla|18.3|28.9|42.2|534||||
    mantequilla-almendra|Mantequilla de almendra|mantequilla almendra almond butter|21|18.8|55.5|614|1 cucharada|16||
    mayonesa|Mayonesa|mayonesa mayonnaise|1|0.6|74.8|680|1 cucharada|14||
    chicharron-bolsa|Chicharrones de bolsa|chicharron chicharrones snack pork rinds|54.6|9|25|479||||0
    papas-tostadas|Papas tostadas de bolsa|papa papas tostadas chips snack|8.2|53.4|32.3|537||||0
    yuca-tostada|Yuquitas tostadas de bolsa|yuca yuquitas tostadas chips snack|3.7|63.2|27|511||||0
    tortilla-chips|Tortillas tostadas (nachos)|tortilla tostadas nachos chips snack|7.1|67.8|20.7|472||||
    palomitas|Palomitas sin aceite|palomitas popcorn snack|12.9|77.8|4.5|387||||
    palomitas-micro|Palomitas de microondas|palomitas popcorn microondas snack|7.3|45.1|43.6|583||||
    mani-salado|Maní tostado con sal|mani tostado salado peanuts snack|27.5|16.2|51.7|640||||0
    galleta-dulce|Galleta dulce sencilla|galleta galletas dulce cookie|6.5|78.4|11.8|446||||0
    galleta-soda|Galleta de soda|galleta galletas soda cracker salada|9.7|83.8|1.2|385||||0
    naranitas|Naranitas, cereal (Jack's)|naranitas naranjitas jacks cereal naranja|4|88|2|400|1 porción|25|Bolsa de 300 g|2
    fusion-mix-jacks|Fusión Mix Naranitas y Roditas (Jack's)|fusion mix naranitas naranjitas roditas jacks cereal|8|84|4|400|1 porción|25||2
    trijuelas-miel|Trijuelas Miel, cereal (Jack's)|trijuelas miel jacks cereal|5|62.5|2.5|290|1 porción|40||2
    meneitos|Meneitos clásicos (Jack's)|meneitos jacks snack queso|5|55|35|550|1 porción|20|Bolsa de 115 g|2
    picaritas|Picaritas Barbacoa (Jack's)|picaritas barbacoa jacks snack|4|56|36|560|1 bolsa|75||2
    poropoz|Poropoz (Jack's)|poropoz jacks snack|3.3|93.3|0|400|1 bolsa|70||2
    pop-grains|Pop Grains queso cheddar (Jack's)|pop grains jacks queso cheddar snack|4|64|28|520|1 porción|25|Bolsa de 175 g|2
    tronaditas|Tronaditas (Tosty)|tronaditas tosty snack tortilla|8|52|32|560|1 porción|25||2
    chirulitos|Chirulitos (Tosty)|chirulitos tosty snack queso|4|60|30|520|1 porción|25||2
    papiolas|Papiolas queso (Tosty)|papiolas tosty snack queso palomitas|6.7|46.7|40|533|1 paquete|30||2
    quesitos|Quesitos (Tosty)|quesitos tosty snack queso|12|52|28|520||||3
    bolitas-queso|Bolitas de queso (Tosty)|bolitas queso tosty snack|4|52|28|520||||3
    papas-kitty|Papas tostadas (Kitty)|papas tostadas kitty chips snack|6.7|56.7|33.3|533|1 paquete|30||2
    chicharricos|Chicharricos con limón (Rumba)|chicharricos rumba chicharron limon snack|56|0|36|560||||3
    bizcocho-palmareno|Bizcocho (Palmareño)|bizcocho bizcochos palmareno queso|24|46.7|26.7|500||||3
    chiky|Chiky, galletas (Pozuelo)|chiky chicky pozuelo galleta galletas chocolate|5|67.5|22.5|500|1 galleta|6.7||2
    chiky-secreto|Chiky Mundo Secreto (Pozuelo)|chiky chicky pozuelo mundo secreto galleta galletas chocolate|5|70|22.5|500|1 galleta|6.7||2
    yipy|Yipy, galleta (Pozuelo)|yipy pozuelo galleta galletas chocolate|3.6|63.8|28.4|514||||3
    recreo|Recreo, galletas (Pozuelo)|recreo pozuelo galleta galletas|4.2|70.8|20.8|483||||3
    cremas-pozuelo|Cremas mixtas, galletas (Pozuelo)|cremas cremita pozuelo galleta galletas|6.3|69.8|22.2|476|1 porción|31.5||2
    maria-pozuelo|María, galletas (Pozuelo)|maria pozuelo galleta galletas|4.8|76.2|11.9|429|1 galleta|4.2||2
    soda-pozuelo|Soda, galletas (Pozuelo)|soda pozuelo galleta galletas salada cracker|9.1|72.7|9.1|409|1 galleta|5.5||2
    mantequilla-pozuelo|Mantequilla, galletas (Pozuelo)|mantequilla pozuelo galleta galletas|7.7|65.4|21.2|481||||3
    club-extra|Club Extra (Pozuelo)|club extra social pozuelo galleta galletas salada|8|64|18|460|1 paquete|25||2
    bokitas|Bokitas (Pozuelo)|bokitas boquitas pozuelo galleta galletas salada|5.5|63.5|22.1|483||||2
    oreo|Oreo|oreo nabisco galleta galletas chocolate|5.6|72.2|19.4|472||||3
    tapita|Tapita wafer (Gallito)|tapita tapitas gallito wafer chocolate galleta|6.7|60|30|533|1 porción|30||2
    guayabita|Barra Guayabita (Gallito)|guayabita guayabitas gallito chocolate guayaba|2.6|68.6|20|466|1 barra|35||2
    sorbeto-gallito|Sorbeto de vainilla (Gallito)|sorbeto sorbetos gallito vainilla galleta wafer|4.3|68.1|25.5|519|1 porción|23.5||2
    rush-chips|Rush Chips, galletas (Gallito)|rush chips gallito galleta galletas chocolate|4.7|69.8|23.3|507|1 porción|43||2
    choys|Choys, chocolate (Gallito)|choys gallito chocolate caramelo arroz|1.8|70.2|17.5|439||||3
    branfrut|Barra BranFrut|branfrut barra cereal|5|64.5|15|405||||3
    bimbo-cuadrado|Pan cuadrado (Bimbo)|pan cuadrado blanco bimbo bread|10.3|51.2|2.4|268||||2
    bimbo-integral|Pan 100% integral (Bimbo)|pan integral bimbo bread whole wheat|11|51.4|3.1|276||||2
    bimbo-light|Pan cuadrado light (Bimbo)|pan cuadrado light bimbo bread|10.5|50|0.9|245|1 rebanada|22||2
    rapiditas|Rapiditas pequeñas, tortilla (Bimbo)|rapiditas tortilla harina bimbo wrap|9.2|43.1|10|300|1 tortilla|26||2
    tortiricas|TortiRicas, tortilla de maíz|tortiricas tortilla maiz|4|40|2|180||||2
    corn-flakes|Corn Flakes (Nestlé)|corn flakes cereal nestle maiz|6|80|2|366||||2
    dp-griego|Yogurt griego (Dos Pinos)|yogur yogurt griego dos pinos greek|8|5.3|2|73|1 envase|150||2
    dp-griego-original|Yogurt griego original (Dos Pinos)|yogur yogurt griego original dos pinos greek|8|4.7|2.7|80|1 envase|150||2
    dp-deligurt|Yogurt Deligurt (Dos Pinos)|deligurt yogur yogurt dos pinos|3.5|5.5|0.3|38|1 envase|200||2
    dp-proteina|Leche + Proteína Plus (Dos Pinos)|leche proteina plus dos pinos milk protein deslactosada|4.8|4.4|0.3|39|1 vaso (250 ml)|250||2
    dp-delactomy|Leche Delactomy descremada (Dos Pinos)|delactomy deslactosada leche descremada dos pinos milk|3.2|4.8|0.2|36|1 vaso (250 ml)|250||2
    dp-semi|Leche semidescremada (Dos Pinos)|leche semidescremada dos pinos milk 2%|3.2|4.8|2|50|1 vaso (250 ml)|250||2
    dp-chocoleche|Choco Leche (Dos Pinos)|choco leche chocoleche chocolate dos pinos milk|3|13|2|82|1 porción|200||2
    dp-polvo|Leche en polvo (Dos Pinos)|leche polvo dos pinos pinito|25|37.5|25.9|484||||3
    dp-natilla|Natilla (Dos Pinos)|natilla dos pinos sour cream|3.3|6.7|10|143|1 cucharada|15||2
    trits|Trits, helado (Dos Pinos)|trits helado dos pinos ice cream|3.3|33.3|13.3|267|1 porción|100||2
    sardimar-vegetales|Atún light con vegetales (Sardimar)|atun sardimar vegetales light lata tuna|10.9|5.5|3.6|109|1 porción|55||2
    salchicha-cinta-azul|Salchicha de pavo (Cinta Azul)|salchicha salchichas pavo cinta azul hot dog|12|8|7|140||||2
    fud-mortadela|Mortadela (FUD)|mortadela fud|13|5|3|99||||3
    ducal-volteados|Frijoles negros volteados (Ducal)|frijoles negros molidos volteados ducal refritos|5.4|15.4|6.2|131|1 porción|130||2
    ducal-molidos|Frijoles molidos (Ducal)|frijoles molidos ducal refritos|5|14|8|150||||2
    lizano|Salsa Lizano|salsa lizano inglesa|0|20|0|83|1 cucharada|15||2
    lizano-mayonesa|Mayonesa (Lizano)|mayonesa lizano mayonnaise|6.7|6.7|30|300|1 cucharada|15||2
    banquete-tomate|Salsa de tomate (Banquete)|salsa tomate ketchup banquete|0|22.7|0|93|1 cucharada|15||2
    tropical-te|Té frío (Tropical)|te frio tropical iced tea bebida|0|5|0|20|1 vaso (250 ml)|250||2
    fanta-kolita|Fanta Kolita|fanta kolita gaseosa refresco soda|0|9.1|0|38|1 vaso (250 ml)|250||2
    tampico|Jugo de naranja (Tampico)|tampico jugo naranja bebida|0|8|0|32|1 vaso (250 ml)|250||3
    """
}
