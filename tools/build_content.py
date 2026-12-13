"""Build the app's content database from the extracted APK media.

Writes:
  assets/content/content.json   - topics, lessons and learning items used by the app
  docs/media_catalog.csv/.json  - flat catalog for content editors
  tools/translations.csv        - created once; editors fill in verified Kirikeni spellings

Every audio file in assets/audio must be assigned to exactly one topic (or be a
UI sound / example sentence attached to an item). The script fails loudly when a
file is unassigned or assigned twice, so new recordings cannot silently go missing.

English labels describe what each recording means (derived from the original
file names). Kirikeni spellings are NEVER invented here: they come only from
tools/translations.csv, which must be filled from verified sources and
native-speaker review.

Usage:  python tools/build_content.py
"""
from __future__ import annotations

import csv
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
AUDIO_DIR = ROOT / 'assets' / 'audio'
IMAGE_DIR = ROOT / 'assets' / 'images'
OUT_JSON = ROOT / 'assets' / 'content' / 'content.json'
TRANSLATIONS = ROOT / 'tools' / 'translations.csv'
LESSON_SIZE = 8

UI_SOUNDS = {'button_tap', 'quiz_correct', 'quiz_wrong'}

# Wakirike Development Coalition video course (YouTube channel "Wakirike KirikeBese",
# playlist PLE121yz3KfRlr059PWjCT6HjR3zy-XqYi). topic = matching app topic, or None.
VIDEOS = [
    ('-KqiFQuHvBU', 'Lesson 1 · Introduction to the Wakirike language', None),
    ('VoEsaM0CesI', 'Lesson 2 · The Wakirike alphabet', 'alphabet'),
    ('BGwwn-kpunk', 'Lesson 3 · Diacritics (tones) part 1', 'tones'),
    ('1xm39B-_U1Q', 'Lesson 4 · Diacritics (tones) part 2', 'tones'),
    ('vz29AkzcojY', 'Lesson 5 · Numbers', 'numbers'),
    ('wUk2z0vwD8o', 'Lesson 6 · Greetings', 'greetings'),
    ('Q7rVKt9CMgQ', 'Lesson 7 · Pronouns', 'pronouns'),
    ('9Q111oTyyW0', 'Lesson 8 · Family relationships', 'family'),
    ('I1K7q9NTW9c', 'Lesson 9 · Common words and phrases', 'common'),
    ('7b1cMIoBD5s', 'Lesson 10 · Common words and phrases 2', 'phrases'),
    ('FARYRb8COV0', 'Lesson 11 · Opposites', None),
    ('XPBcDWkurrM', 'Lesson 12 · Tenses', None),
    ('KqKrY4jeKcM', 'Lesson 13 · Daily activities', 'activities'),
    ('AMRrEoUF7JU', 'Lesson 14 · Emotions', 'emotions'),
]

GROUPS = [
    ('foundations', 'Foundations'),
    ('conversation', 'Conversation'),
    ('people', 'People & Health'),
    ('nature', 'Nature & Animals'),
    ('everyday', 'Everyday Life'),
    ('culture', 'Culture & Faith'),
]

# id, title, subtitle, group, icon image, colour (ARGB hex)
TOPICS = [
    ('alphabet', 'Alphabet', 'Letters, sounds and example sentences', 'foundations', 'a.jpg', 'FF4F46E5'),
    ('numbers', 'Numbers', 'Counting from one to five thousand', 'foundations', 'numbers.jpg', 'FF0EA5E9'),
    ('money', 'Money', 'Naira notes and coins', 'foundations', 'hundrednaira.jpg', 'FF16A34A'),
    ('tones', 'Tone & Stress', 'Words that change meaning with tone', 'foundations', 'stress_ic.png', 'FF9333EA'),
    ('greetings', 'Greetings', 'Hello, goodbye and polite words', 'conversation', 'greeting_ic.png', 'FFF59E0B'),
    ('phrases', 'Everyday Phrases', 'Questions and useful sentences', 'conversation', 'learn.jpg', 'FFEA580C'),
    ('common', 'Common Words', 'Short words you will use every day', 'conversation', 'commonwords_ic.png', 'FF0891B2'),
    ('pronouns', 'Pronouns', 'I, you, he, she, we, they...', 'conversation', 'pronoun_icon.jpg', 'FF7C3AED'),
    ('family', 'Family', 'Relatives and relationships', 'people', 'family_icon.png', 'FFDB2777'),
    ('emotions', 'Feelings', 'Emotions and moods', 'people', 'emotions.png', 'FFE11D48'),
    ('body', 'Human Body', 'Body parts', 'people', 'humanbody.png', 'FFF97316'),
    ('health', 'Health & Illness', 'Sickness, pain and the clinic', 'people', 'ill.jpg', 'FFDC2626'),
    ('animals', 'Animals', 'Wild and domestic animals', 'nature', 'animal_icon.jpg', 'FFB45309'),
    ('birds', 'Birds', 'Birds of land, river and sea', 'nature', 'bird_icon.jpg', 'FF0284C7'),
    ('fish', 'Fish & Sea Life', 'Fish, crabs and shellfish', 'nature', 'fish_icon.jpeg', 'FF0369A1'),
    ('insects', 'Insects & Crawlers', 'Insects, worms and other small creatures', 'nature', 'insect_icon.jpg', 'FF65A30D'),
    ('nature', 'Nature & Places', 'Land, water, sky and weather', 'nature', 'nature.jpg', 'FF15803D'),
    ('food', 'Food & Plants', 'Fruits, vegetables and staples', 'everyday', 'pineapple.jpg', 'FF84CC16'),
    ('colours', 'Colours', 'Colours and how to describe them', 'everyday', 'color_icon.jpeg', 'FFEC4899'),
    ('shapes', 'Shapes', 'Circles, squares and polygons', 'everyday', 'shapes_ic.jpg', 'FF6366F1'),
    ('household', 'Household', 'Things around the home', 'everyday', 'household.jpg', 'FFA16207'),
    ('fashion', 'Clothing & Fashion', 'Clothes, shoes and accessories', 'everyday', 'fashion_icon.jpeg', 'FFC026D3'),
    ('time', 'Date & Time', 'Times of day, days and seasons', 'everyday', 'dateandtime_icon.png', 'FF0D9488'),
    ('activities', 'Daily Activities', 'Things we do every day', 'everyday', 'dailyactivities_ic.png', 'FF2563EB'),
    ('education', 'Education', 'School, reading and writing', 'everyday', 'education_icon.png', 'FF1D4ED8'),
    ('fishing', 'Fishing & Waterfront', 'Canoes, hooks and the fishing port', 'everyday', 'fishing_icon.png', 'FF0E7490'),
    ('proverbs', 'Proverbs & Sayings', 'Wisdom from Wakirike elders', 'culture', 'proverbs.jpg', 'FF92400E'),
    ('faith', 'Faith', 'Church, prayer and praise', 'culture', 'faith_icon.png', 'FF7E22CE'),
    ('bible', 'Books of the Bible', 'Genesis to Revelation', 'culture', 'bible.jpg', 'FF5B21B6'),
]

# Topic contents, in teaching order. One entry per line: "stem" or "stem = English label".
# Stems without a label are title-cased automatically.
ITEMS = {
'alphabet': '''
a = A a
b = B b
btwo = Ḅ ḅ
ch = Ch ch
d = D d
dtwo = Ḍ ḍ
e = E e
etwo = Ẹ ẹ
f = F f
g = G g
gb = Gb gb
gw = Gw gw
h = H h
i = I i
itwo = Ị ị
j = J j
k = K k
kp = Kp kp
kw = Kw kw
l = L l
m = M m
n = N n
ntwo = Ñ ñ
nw = Nw nw
ny = Ny ny
o = O o
otwo = Ọ ọ
p = P p
r = R r
s = S s
t = T t
u = U u
utwo = Ụ ụ
v = V v
w = W w
y = Y y
z = Z z
''',
'numbers': '''
n_one = One
n_two = Two
n_three = Three
n_four = Four
n_five = Five
n_six = Six
n_seven = Seven
n_eight = Eight
n_nine = Nine
n_ten = Ten
n_eleven = Eleven
n_twelve = Twelve
n_thirteen = Thirteen
n_fourteen = Fourteen
n_fifteen = Fifteen
n_sixteen = Sixteen
n_seventeen = Seventeen
n_eighteen = Eighteen
n_nineteen = Nineteen
n_twenty = Twenty
n_twentyone = Twenty-one
n_twentytwo = Twenty-two
n_twentythree = Twenty-three
n_twentyfour = Twenty-four
n_twentyfive = Twenty-five
n_twentysix = Twenty-six
n_twentyseven = Twenty-seven
n_twentyeight = Twenty-eight
n_twentynine = Twenty-nine
n_thirty = Thirty
n_thirtyone = Thirty-one
n_thirytwo = Thirty-two
n_thirtythree = Thirty-three
n_thirtyfour = Thirty-four
n_thirtyfive = Thirty-five
n_thirtysix = Thirty-six
n_thirtyseven = Thirty-seven
n_thirtyeight = Thirty-eight
n_thirtynine = Thirty-nine
n_forty = Forty
n_fortyone = Forty-one
n_fortytwo = Forty-two
n_fortythree = Forty-three
n_fortyfour = Forty-four
n_fortyfive = Forty-five
n_fortysix = Forty-six
n_fortyseven = Forty-seven
n_fortyeight = Forty-eight
n_fortynine = Forty-nine
n_fifty = Fifty
n_sixty = Sixty
n_seventy = Seventy
n_eighty = Eighty
n_ninety = Ninety
n_onehundred = One hundred
n_twohundred = Two hundred
n_threehundred = Three hundred
n_fourhundred = Four hundred
n_fivehundred = Five hundred
n_sixhundred = Six hundred
n_sevenhundred = Seven hundred
n_eighthundred = Eight hundred
n_ninehundred = Nine hundred
n_oethousand = One thousand
n_twothousand = Two thousand
n_threethousand = Three thousand
n_fourthousand = Four thousand
n_fourthousandandten = Four thousand and ten
n_fivethousand = Five thousand
numbers = Numbers
count = Count
''',
'money': '''
money = Money
fivenaira = Five naira (₦5)
tennaira = Ten naira (₦10)
twentynaira = Twenty naira (₦20)
fiftynaira = Fifty naira (₦50)
onehunderdnaira = One hundred naira (₦100)
twohundrednaira = Two hundred naira (₦200)
fivehundrednaira = Five hundred naira (₦500)
onethousandnaira = One thousand naira (₦1000)
''',
'tones': '''
stess_blade = Blade
stress_badsmell = Bad smell
stress_cane = Cane
stress_cough = Cough
stress_dance = Dance
stress_day = Day
stress_deep = Deep
stress_field = Field
stress_flat_hat = Flat hat
stress_hand = Hand
stress_hold = Hold
stress_i = I
stress_inlaw = In-law
stress_law = Law
stress_missing = Missing
stress_mulletfish = Mullet fish
stress_name = Name
stress_nit = Nit
stress_parrot = Parrot
stress_petrified = Petrified
stress_pomade = Pomade
stress_ricefruit = Rice fruit
stress_selfish = Selfish
stress_shoulders = Shoulders
stress_thread = Thread
stress_town = Town
stress_you = You
''',
'greetings': '''
greetings = Greetings
goodmorning = Good morning
goodnight = Good night
goodbye = Goodbye
welcome = Welcome
igreetyou = I greet you
greeteveryone = Greet everyone
howareu = How are you?
amfine = I am fine
howisurfam = How is your family?
whatsyourname = What is your name?
thankyou = Thank you
please = Please
sorry = Sorry
itsokay = It's okay
mister = Mister (Mr)
mrs = Mrs
''',
'phrases': '''
comewithme = Come with me
followme = Follow me
sendme = Send me
goandbring = Go and bring it
omeandtake = Come and take it
goandreturnsafely = Go and return safely
whereareyou = Where are you?
wheredouwork = Where do you work?
wherewereuyesterday = Where were you yesterday?
whosthat = Who is that?
whohelpedu = Who helped you?
whathappened = What happened?
isyourmomanddadhome = Are your mum and dad at home?
areyoufromokrika = Are you from Okrika?
wearefromokrika = We are from Okrika
someoneiscallingu = Someone is calling you
someoneislookingforyou = Someone is looking for you
knowmysister = Do you know my sister?
sheknowsyouverywell = She knows you very well
heshouldtellyouhimself = He should tell you himself
hecameearly = He came early
girlwashappy = The girl was happy
shesagirl = She is a girl
youareaman = You are a man
amawoman = I am a woman
iloveyou = I love you
iwanttoeat = I want to eat
dontwanttofight = I don't want to fight
makemistakes = Making mistakes
feedthechildren = Feed the children
thatmanson = That man's son
riverbehindmyhouse = The river behind my house
crocodileinlake = There is a crocodile in the lake
countthestars = Count the stars
harmattaniscold = The harmattan is cold
attheceremony = At the ceremony
anikanika = Anikanika
italisa = Italisa
''',
'common': '''
yescw = Yes
nocw = No
herecw = Here
therecw = There
thatcw = That
whatcw = What
whocw = Who
whomcw = Whom
whencw = When
wherecw = Where
how = How
maybe = Maybe
ready = Ready
truecw = True
wrongcw = Wrong
gocw = Go
walkcw = Walk
jumpcw = Jump
startcw = Start
stopcw = Stop
continuecw = Continue
wait_cw = Wait
putcw = Put
givecw = Give
givemwcw = Give me
listencw = Listen
forgivemecw = Forgive me
wrestlecw = Wrestle
singsongcw = Sing a song
lightcw = Light
joycw = Joy
mancw = Man
womancw = Woman
nobodycw = Nobody
somebody = Somebody
smallcw = Small
slimcw = Slim
slowcw = Slow
fast = Fast
fat = Fat
hot = Hot
lie = Lie
song = Song
nipappam = Nipappam
odara = Odara
''',
'pronouns': '''
ipronoun = I
youpronoun = You (one person)
he = He
she = She
we = We
youplural = You (plural)
they = They
theyanimals = They (animals)
mine = Mine
yours = Yours
his = His
hers = Hers
our = Our
ours = Ours
yourplural = Your (plural)
their = Their
theirs = Theirs
theirsanimals = Theirs (animals)
myself = Myself
himself = Himself
herself = Herself
themselves = Themselves
thispronoun = This
that = That
these = These
those = Those
thisismine = This is mine
greetings_pronouns = Greetings with pronouns
''',
'family': '''
family = Family
father = Father
mother = Mother
brother = Brother
sister = Sister
son = Son
daughter = Daughter
twins = Twins
husbandfam = Husband
wifefam = Wife
grandfather = Grandfather
grandmother = Grandmother
greatgrandfather = Great-grandfather
greatgrandmother = Great-grandmother
unclefather = Uncle (father's side)
unclemother = Uncle (mother's side)
auntyone = Aunt (1)
auntytwo = Aunt (2)
auntythree = Aunt (3)
auntyfour = Aunt (4)
cousindad = Cousin (father's side)
cousinmom = Cousin (mother's side)
nephewone = Nephew (1)
nephewtwo = Nephew (2)
neiceone = Niece (1)
niecetwo = Niece (2)
fatherinlaw = Father-in-law
motherinlaw = Mother-in-law
brothersinlaw = Brothers-in-law
sisterinlaw = Sister-in-law
sistersinlaw = Sisters-in-law
soninlaw = Son-in-law
daughterinlaw = Daughter-in-law
firstborn = First-born
fbson = First-born son
firstdaughter = First daughter
secondborn = Second-born
lastborn = Last-born
adoptedchild = Adopted child
fosterchild = Foster child
stubbornchild = Stubborn child
relation = Relation
relationsfam = Relations
heisarelation = He is a relation
theyarefamilymembers = They are family members
motherhascome = Mother has come
grandmaisalive = Grandma is alive
grandpadied = Grandpa died
husbandisgood = My husband is good
mywifeisadoctor = My wife is a doctor
''',
'emotions': '''
happy = Happy
sad = Sad
angry = Angry
afraid = Afraid
scared = Scared
amazed = Amazed
annoyed = Annoyed
anxious = Anxious
nervous = Nervous
worried = Worried
calm = Calm
untroubled = Untroubled
confused = Confused
curious = Curious
doubtful = Doubtful
disappointed = Disappointed
unhappy = Unhappy
uncomfortable = Uncomfortable
lonely = Lonely
shy = Shy
ashamed = Ashamed
proud = Proud
arrogant = Arrogant
humble = Humble
brave = Brave
kind = Kind
malicious = Malicious
forgetful = Forgetful
satisfied = Satisfied
energetic = Energetic
exhausted = Exhausted
tired = Tired
hungry = Hungry
thirsty = Thirsty
''',
'body': '''
head = Head
hair = Hair
forehead = Forehead
eye = Eye
ear = Ear
nose = Nose
nostrils = Nostrils
mouth = Mouth
teeth = Teeth
tongue = Tongue
chin = Chin
jaw = Jaw
neck = Neck
shoulder = Shoulder
collarbone = Collarbone
chest = Chest
breast = Breast
nipple = Nipple
armpit = Armpit
hand = Hand
righthand = Right hand
palm = Palm
finger = Finger
thumb = Thumb
fingernail = Fingernail
rib = Rib
stomach = Stomach
navel = Navel
waist = Waist
intestine = Intestine
liver = Liver
kidney = Kidney
womb = Womb
leg = Leg
thigh = Thigh
knee = Knee
shin = Shin
sideshin = Side of the shin
calf = Calf
ankle = Ankle
heel = Heel
toe = Toe
toenail = Toenail
penis = Penis
scrotum = Scrotum
testicle = Testicle
vagina = Vagina
''',
'health': '''
fever = Fever
cold_ill = Cold (illness)
cough = Cough
coughgreen = Cough with phlegm
headache = Headache
toothache = Toothache
sorethroat = Sore throat
bodypain = Body pain
chestpain = Chest pain
stomachache = Stomach ache
stomachupset = Upset stomach
stooling = Stooling (diarrhoea)
cramp = Cramp
boil = Boil
witlow = Whitlow
skinrash = Skin rash
skinburn = Skin burn
moleonskin = Mole on the skin
crawcraw = Craw-craw (itchy skin)
ringworm = Ringworm
eczema = Eczema
conjuctuvitis = Conjunctivitis
measles = Measles
athsma = Asthma
hbp = High blood pressure
diabetes = Diabetes
ulcer = Ulcer
epilepsy = Epilepsy
dropsy = Dropsy
leprosy = Leprosy
looddisease = Blood disease
gonorrhea = Gonorrhoea
syphillis = Syphilis
bittenbysnake = Bitten by a snake
gotohospital = Go to the hospital
''',
'animals': '''
lion = Lion
leopardandtiger = Leopard and tiger
cheetahandjaguar = Cheetah and jaguar
elephant = Elephant
giraffe = Giraffe
zebra = Zebra
hippo = Hippopotamus
gorilla = Gorilla
ape = Ape
monkey = Monkey
hyena = Hyena
jackal = Jackal
wolf = Wolf
fox = Fox
deer = Deer
gazelle = Gazelle
camel = Camel
kangaroo = Kangaroo
horse = Horse
donkey = Donkey
cow = Cow
sheep = Sheep
ram = Ram
castratedram = Castrated ram
hegoat = He-goat
castratedhegoat = Castrated he-goat
shegoat = She-goat
pig = Pig
hog = Hog
wildbushpig = Wild bush pig
dog = Dog
cat = Cat
rabbit = Rabbit
hare = Hare
grasscutter = Grasscutter
squirrel = Squirrel
porcupine = Porcupine
hedgehog = Hedgehog
ferret = Ferret
rat = Rat
mouse = Mouse
bat = Bat
crocodile = Crocodile
alligator = Alligator
tortoise = Tortoise
turtle = Turtle
frog = Frog
toad = Toad
lizard = Lizard
agama = Agama lizard
wallgecko = Wall gecko
skink_sandlizard = Skink (sand lizard)
iguana = Iguana
chameleon = Chameleon
snake = Snake
python = Python
boa = Boa
greensnake = Green snake
cottenmouth = Cottonmouth snake
africanhousesnake = African house snake
''',
'birds': '''
cock = Cock
hen = Hen
duck = Duck
turkey = Turkey
guineafowl = Guinea fowl
pigeon = Pigeon
dove = Dove
parrot = Parrot
eagle = Eagle
baldeagle = Bald eagle
stellar_sea_eagle = Steller's sea eagle
hawkandfalcon = Hawk and falcon
kite = Kite
vulture = Vulture
owl = Owl
crow = Crow
raven = Raven
sparrow = Sparrow
swallowbird = Swallow
weaverbird = Weaver bird
woodpecker = Woodpecker
kingfisher = Kingfisher
hummingbird = Hummingbird
nightingalebird = Nightingale
lark = Lark
skylark = Skylark
canary = Canary
scissorstail = Scissor-tail
snipe = Snipe
heron = Heron
bigheron = Big heron
eagret = Egret
crane = Crane
cormorant = Cormorant
gull = Gull
seagull = Seagull
flamingo = Flamingo
peacock = Peacock
ostrich = Ostrich
penguin = Penguin
kiwi = Kiwi
''',
'fish': '''
tilapia = Tilapia
tilapiacichlid = Tilapia cichlid
catfish = Catfish
catfishlarge = Large catfish
catfishsmaller = Smaller catfish
catfishsmallbody = Small-bodied catfish
flatheadcatfish = Flathead catfish
mudfish = Mudfish
mudfishlarge = Large mudfish
mudskipper = Mudskipper
bongafish = Bonga fish
dryfish = Dried fish
mullet = Mullet
mulletsp = Mullet (species 1)
mulletsptwo = Mullet (species 2)
mulletspthree = Mullet (species 3)
sardine = Sardine
sardinesp = Sardine (species)
herring = Herring
flatherring = Flat herring
mackarel = Mackerel
horsemackarel = Horse mackerel
croaker = Croaker
grouper = Grouper
smallgrouper = Small grouper
bassfish = Bass fish
bassfishsmall = Small bass fish
redsnapper = Red snapper
blacksnapper = Black snapper
barracuda = Barracuda
tarpon = Tarpon
tuna = Tuna
salmon = Salmon
codfish = Cod
sole = Sole
solefish = Sole fish
solefishsmall = Small sole fish
flatfish = Flatfish
dabfish = Dab
turbot = Turbot
pampano = Pompano
pampanoflat = Flat pompano
spadefish = Spadefish
spadefishbig = Big spadefish
goldenfishbig = Big golden fish
goldenfishsmall = Small golden fish
silkfish = Silk fish
shiningnose = Shining nose
shiningnosebig = Big shining nose
gourami = Gourami
platy = Platy
mollyfish = Molly fish
transparentfish = Transparent fish
garfish = Garfish
pipefish = Pipefish
cutlassfish = Cutlass fish
flyingfish = Flying fish
toadfish = Toadfish
porcupinefish = Porcupine fish
electricfish = Electric fish
eel = Eel
hagfsh = Hagfish
sandgoby = Sand goby
blackeyegoby = Black-eye goby
sturgeon = Sturgeon
marlin = Marlin
swordfish = Swordfish
sawfish = Sawfish
guitarfish = Guitarfish
stingray = Stingray
shark = Shark
whale = Whale
dolphin = Dolphin
manatee = Manatee
squid = Squid
crab = Crab
earthcrab = Earth crab
mangrovecrab = Mangrove crab
rockcrab = Rock crab
fiddlercrab = Fiddler crab
hermitcrab = Hermit crab
thundercrab = Thunder crab
sandgrabber = Sand grabber
lobster = Lobster
shrimp = Shrimp
stomapod = Mantis shrimp
oyster = Oyster
cockelfish = Cockle
razorclam = Razor clam
perewinkle = Periwinkle
winkle = Winkle
whelk = Whelk
seasnail = Sea snail
''',
'insects': '''
ant = Ant
soldierant = Soldier ant
termite = Termite
honeybee = Honeybee
bumblebee = Bumblebee
wasp = Wasp
butterfly = Butterfly
bandedwoollybear = Banded woolly bear
silkworm = Silkworm
housefly = Housefly
greenbottlefly = Green bottle fly
butfly = Botfly
bullfly = Bull fly
tsetsefly = Tsetse fly
sandfly = Sandfly
firefly = Firefly
mosquito = Mosquito
cockroach = Cockroach
beetle = Beetle
cricket = Cricket
grasshopper = Grasshopper
locust = Locust
cicada = Cicada
prayingmantis = Praying mantis
walkingstick = Walking stick insect
springtail = Springtail
bedbug = Bedbug
lice = Lice
crablice = Crab lice
tick = Tick
jigger = Jigger
maggot = Maggot
spider = Spider
tarantula = Tarantula
scorpion = Scorpion
centipede = Centipede
millipede = Millipede
earthworm = Earthworm
snail = Snail
''',
'nature': '''
sun = Sun
moon = Moon
star = Star
sky = Sky
cloud = Cloud
rain = Rain
rainbow = Rainbow
thunder = Thunder
lightening = Lightning
dew = Dew
air = Air
cold = Cold
fire = Fire
water = Water
earth = Earth
sand = Sand
wetdust = Wet dust
ocean = Ocean
sea = Sea
wave = Wave
river = River
stream = Stream
creek = Creek
lake = Lake
pond = Pond
swamp = Swamp
mangroove = Mangrove
forest = Forest
bigforest = Big forest
bush = Bush
wilderness = Wilderness
desert = Desert
field = Field
path = Path
valley = Valley
hill = Hill
mountain = Mountain
cave = Cave
tree = Tree
leaf = Leaf
flower = Flower
''',
'food': '''
yam = Yam
yellowyam = Yellow yam
cassava = Cassava
garri = Garri
cocoyam = Cocoyam
plantain = Plantain
rice = Rice
beans = Beans
corn = Corn
groundnut = Groundnut
salt = Salt
pepper = Pepper
alligatorpepper = Alligator pepper
onion = Onion
tomato = Tomato
okra = Okra
carrot = Carrot
pumpkin = Pumpkin
pumpkinleaf = Pumpkin leaf
waterleaf = Waterleaf
bitterleaf = Bitter leaf
sentleaf = Scent leaf
palmfriut = Palm fruit
palmfriutbunch = Palm fruit bunch
palmnut = Palm nut
palmoil = Palm oil
palmwinetree = Palm wine tree
coconut = Coconut
coco = Cocoa
sugarcane = Sugarcane
banana = Banana
pineapple = Pineapple
pawpaw = Pawpaw
mango = Mango
guava = Guava
orange_fruit = Orange (fruit)
lemon = Lemon
lime = Lime
apple = Apple
avocadu = Avocado
melon = Melon
watermelon = Watermelon
jackfruit = Jackfruit
custardapple = Custard apple
cherry = Cherry
plume = Plum
apricot = Apricot
blackberry = Blackberry
blueberry = Blueberry
cashewnut = Cashew nut
walnut = Walnut
acorn = Acorn
''',
'colours': '''
red = Red
reddish = Reddish
orange = Orange
yellow = Yellow
yellowish = Yellowish
green = Green
blue = Blue
black = Black
ebonyblackbeauty = Ebony black beauty
deepdark = Deep dark
white = White
whitedesc = White (describing)
whitish = Whitish
whitepants = White pants
ash = Ash colour
mourners_black = Mourners wear black
''',
'shapes': '''
circle = Circle
triangle = Triangle
square = Square
rectangle = Rectangle
trapezium = Trapezium
pentagon = Pentagon
hexagon = Hexagon
heptagon = Heptagon
octagon = Octagon
nonagon = Nonagon
decagon = Decagon
''',
'household': '''
kitchen = Kitchen
bed = Bed
mattress = Mattress
pillow = Pillow
bedsheet = Bedsheet
mat = Mat
chair = Chair
table = Table
fan = Fan
fridge = Fridge
lamp = Lamp
clock = Clock
bell = Bell
box = Box
bookcase = Bookcase
key = Key
padlock = Padlock
broom = Broom
bucket = Bucket
waterpot = Water pot
kettle = Kettle
bowl = Bowl
dishes = Dishes
drinkingcup = Drinking cup
tablespoon = Tablespoon
ladel = Ladle
knife = Knife
machete = Machete
axe = Axe
mortar = Mortar
pestle = Pestle
matches = Matches
comb = Comb
chewingstick = Chewing stick
''',
'fashion': '''
clothes = Clothes
cloth = Cloth
shirt = Shirt
trousers = Trousers
pant = Pants
boxer = Boxers
singlet = Singlet
brassiere = Brassiere
coat = Coat
velvet = Velvet
hat = Hat
shoe = Shoe
slippers = Slippers
handbag = Handbag
earring = Earring
pomade = Pomade
''',
'time': '''
time = Time
whatisthetime = What is the time?
earlymorn = Early morning
veryearly = Very early
morning = Morning
afternoon = Afternoon
evening = Evening
nightfall = Nightfall
night = Night
day = Day
daylight = Daylight
darkness = Darkness
today = Today
tomorrow = Tomorrow
yesterday = Yesterday
lastweek = Last week
month = Month
daily = Daily
late = Late
''',
'activities': '''
wake = Wake up
standup = Stand up
stand = Stand
sitdown = Sit down
brushteeth = Brush your teeth
teethisclean = The teeth are clean
bath = Bath
takebath = Take a bath
wash = Wash
washdishes = Wash the dishes
clean = Clean
sweep = Sweep
sweepthehouse = Sweep the house
cookfood = Cook food
eat = Eat
gotowork = Go to work
gototoilet = Go to the toilet
doexercise = Do exercise
run = Run
fall = Fall
fight = Fight
dance = Dance
sing = Sing
laugh = Laugh
cry = Cry
talk = Talk
call = Call
come = Come
bring = Bring
take = Take
remove = Remove
sleep = Sleep
wanttosleep = I want to sleep
''',
'education': '''
school = School
thisismysch = This is my school
schoolbag = School bag
teacher = Teacher
thenameofmyteacher = The name of my teacher
teach = Teach
learn = Learn
read = Read
readbook = Read a book
write = Write
icanreadandwrite = I can read and write
book = Book
pen = Pen
language = Language
english = English
englang = English language
whatdidyoulearninsch = What did you learn in school?
''',
'fishing': '''
canoe = Canoe
paddle = Paddle
hook = Fish hook
bait = Bait
fishbasket = Fish basket
fishingport = Fishing port
gotowaterfront = Go to the waterfront
''',
'proverbs': '''
onemansmeat = One man's meat
communityeffort = Community effort
wasteeffort = Wasted effort
boldachieve = The bold achieve
carefulsay = Be careful what you say
childgrows = A child grows
experience = Experience
hungryshouldeat = The hungry should eat
missesmeal = One who misses a meal
dropsofwater = Drops of water
labourerwages = A labourer's wages
leadersfart = A leader's fart
dontknowwhattheywilleat = They don't know what they will eat
yourplayneverends = Your play never ends
aftervictory = After victory
brothermasquerade = Brother masquerade
dancingback = Dancing back
''',
'faith': '''
god = God
jesuschrist = Jesus Christ
holyspirit = Holy Spirit
heaven = Heaven
bible = Bible
church = Church
amgoingtochurch = I am going to church
gotochurch = Go to church
prayer = Prayer
letspray = Let us pray
praise = Praise
letuspraisethelord = Let us praise the Lord
worship = Worship
faith = Faith
grace = Grace
mercy = Mercy
peace = Peace
sin = Sin
forgive = Forgive
forgivememysins = Forgive me my sins
pophecy = Prophecy
prophet = Prophet
prophets = Prophets
apostle = Apostle
apostles = Apostles
disciples = Disciples
evangelist = Evangelist
evangelists = Evangelists
pastor = Pastor
pastors = Pastors
priest = Priest
priests = Priests
sheperd = Shepherd
godisgood = God is good
goodgod = Good God
godiswithus = God is with us
godlovesme = God loves me
godlovesu = God loves you
fatherlovesme = My Father loves me
miracleworkinggod = Miracle-working God
godblesskirike = God bless Kirike
''',
'bible': '''
gen = Genesis
exodus = Exodus
leveticus = Leviticus
deut = Deuteronomy
joshua = Joshua
judges = Judges
ruth = Ruth
first_sam = 1 Samuel
second_sam = 2 Samuel
first_kings = 1 Kings
second_kings = 2 Kings
first_chron = 1 Chronicles
second_chron = 2 Chronicles
ezra = Ezra
nehemiah = Nehemiah
esther = Esther
job = Job
psalms = Psalms
proverbs = Proverbs
ecc = Ecclesiastes
songsofsolomon = Song of Solomon
isiah = Isaiah
jeremiah = Jeremiah
lamentations = Lamentations
ezekiel = Ezekiel
daniel = Daniel
hosea = Hosea
joel = Joel
amos = Amos
obediah = Obadiah
jonah = Jonah
micah = Micah
nahum = Nahum
habakuk = Habakkuk
zephiniah = Zephaniah
haggai = Haggai
zachariah = Zechariah
malachai = Malachi
matt = Matthew
mark = Mark
luke = Luke
john = John
acts = Acts
romans = Romans
first_corin = 1 Corinthians
second_corin = 2 Corinthians
galatians = Galatians
ephisians = Ephesians
philippians = Philippians
colossians = Colossians
first_thess = 1 Thessalonians
second_thess = 2 Thessalonians
first_tim = 1 Timothy
second_tim = 2 Timothy
titus = Titus
philemon = Philemon
hebrew = Hebrews
james = James
first_pet = 1 Peter
second_pet = 2 Peter
first_john = 1 John
second_john = 2 John
third_john = 3 John
jude = Jude
revelation = Revelation
''',
}

# Example-sentence recordings attached to an item (base stem -> sentence stems).
# Files ending in _sentence / _sent are attached automatically to their base stem.
EXTRA_SENTENCES = {
    'a': ['a_s_one', 'a_s_two', 'a_s_three'],
    'e': ['e_s_one', 'e_s_two', 'e_s_three', 'e_s_four', 'e_s_five', 'e_s_six'],
    'i': ['i_s_one', 'i_s_two', 'i_s_three', 'i_s_four', 'i_s_five', 'i_s_six'],
    'o': ['o_s_one', 'o_s_two', 'o_s_three', 'o_s_four', 'o_s_five', 'o_s_six'],
    'u': ['u_s_one', 'u_s_two', 'u_s_three', 'u_s_four', 'u_s_five', 'u_s_six'],
    'ash': ['ashcolour_sent'],
    'cheetahandjaguar': ['cheetah_sentence'],
    'dryfish': ['driedfish_sentence'],
    'forehead': ['forehead_lucky_sentence'],
    'jesuschrist': ['jesus_sentence'],
    'orange': ['orange_shirt'],
    'red': ['redtrouser_sentence'],
    'shoe': ['shoes_sent'],
    'trousers': ['trouser_sent'],
    'termite': ['termites_sent'],
    'weaverbird': ['weaverbird_ontree'],
    'yellow': ['yellow_wrapper'],
    'prayer': ['pray_sentence'],
}

# Alternative recordings of the same word.
ALT_AUDIO = {
    'africanhousesnake': ['africanhousesnakenew'],
    'tortoise': ['tortise'],
}

# Sentence recordings whose word has no separate recording: they become sentence items.
STANDALONE_SENTENCES = {
    'back_sentence': ('body', 'Back (in a sentence)'),
    'elbow_sentence': ('body', 'Elbow (in a sentence)'),
    'bedurinate_sentence': ('activities', 'Wetting the bed (in a sentence)'),
    'jug_sentence': ('household', 'Jug (in a sentence)'),
    'washpot_sentence': ('household', 'Washing pot (in a sentence)'),
    'schooldoor_sentence': ('education', 'School door (in a sentence)'),
    'study_sentence': ('education', 'Study (in a sentence)'),
}

# Image file for stems whose picture is named differently.
IMAGE_OVERRIDES = {
    'b': 'b_two.jpg', 'dtwo': 'd_one.jpg', 'etwo': 'e_two.jpg', 'itwo': 'i_two.jpg',
    'ntwo': 'n_two.jpg', 'otwo': 'o_two.jpg', 'utwo': 'u_two.jpg',
    'avocadu': 'avocado.jpeg', 'bandedwoollybear': 'bandedwlybear.jpg', 'bassfish': 'bigbassfish.jpg',
    'bassfishsmall': 'smallbassfish.jpg', 'bongafish': 'bonga.jpg', 'butfly': 'botofly.jpg',
    'cashewnut': 'cashew.jpg', 'catfishlarge': 'largecatfish.jpg', 'cheetahandjaguar': 'cheetah.jpeg',
    'coco': 'cocoa.jpg', 'cormorant': 'comorant.png', 'drinkingcup': 'cup.jpg', 'dryfish': 'driedfish.jpg',
    'eagret': 'egret.png', 'earring': 'earrings.jpg', 'englang': 'englishlanguage.jpg',
    'goldenfishbig': 'goldenfish.jpg', 'hagfsh': 'hagfish.jpg', 'handbag': 'bag.jpg', 'hawkandfalcon': 'hawk.png',
    'hill': 'hills.jpg', 'hook': 'fishhook.png', 'leopardandtiger': 'leopard.jpeg', 'lion': 'animal_icon.jpg',
    'mackarel': 'mackerel.jpg', 'mangroove': 'mangrove.jpg', 'onehunderdnaira': 'hundrednaira.jpg',
    'orange_fruit': 'orange_fruit.jpg', 'palmfriut': 'palmfruit.jpg', 'palmfriutbunch': 'palmfruitbunch.jpg',
    'pampano': 'pampan.jpg', 'pampanoflat': 'flatpampano.jpg', 'plume': 'plum.jpg',
    'prayingmantis': 'prayingmatis.jpg', 'salmon': 'salmn.jpg', 'sandgoby': 'sandgby.jpg',
    'school': 'schl.jpg', 'sentleaf': 'scentleaf.jpg', 'skink_sandlizard': 'sandlizard.jpg',
    'smallgrouper': 'smallgruper.jpg', 'solefishsmall': 'smallsolefish.jpg',
    'stellar_sea_eagle': 'stellarseaeagle.png', 'swordfish': 'swrdfish.png',
    'tilapiacichlid': 'tilapiacichild.jpg', 'trousers': 'trouser.jpg', 'pant': 'pant.jpg',
    'walnut': 'wallnut.jpg', 'wallgecko': 'gecko.png', 'wildbushpig': 'wildpig.jpeg', 'bigforest': 'forest.jpg',
    'family': 'family_icon.png', 'numbers': 'numbers.jpg', 'teacher': 'teacher.jpg', 'lamp': 'lantern.jpg',
    'mudskipper': 'mudskipper.jpg', 'proverbs': 'proverbs.jpg',
}
# Stems that share a name with an unrelated image (do not attach a picture).
NO_IMAGE = {'orange'}


def item_type(topic: str, label: str, stem: str) -> str:
    if topic == 'alphabet':
        return 'letter'
    if topic == 'numbers' and stem.startswith('n_'):
        return 'number'
    if topic == 'money' and stem != 'money':
        return 'number'
    if len(label.replace('(', ' ').split()) >= 3 or label.endswith('?'):
        return 'phrase'
    return 'word'


def humanize(stem: str) -> str:
    return stem.replace('_', ' ').strip().capitalize()


def main() -> int:
    audio = {p.stem: p.name for p in AUDIO_DIR.glob('*.mp3')}
    images = {p.stem.lower(): p.name for p in IMAGE_DIR.iterdir() if p.is_file()}
    errors: list[str] = []
    used: dict[str, str] = {}

    def claim(stem: str, owner: str) -> None:
        if stem not in audio:
            errors.append(f'{owner}: audio file for "{stem}" not found')
        elif stem in used:
            errors.append(f'"{stem}" claimed by both {used[stem]} and {owner}')
        else:
            used[stem] = owner

    for s in UI_SOUNDS:
        claim(s, 'ui')

    # Editor corrections: kirikeni spelling, optional english_override and note columns.
    # The in-app content editor exports this same format.
    translations: dict[str, str] = {}
    english_fix: dict[str, str] = {}
    notes: dict[str, str] = {}
    if TRANSLATIONS.exists():
        with TRANSLATIONS.open(encoding='utf8') as f:
            for row in csv.DictReader(f):
                rid = row['id']
                if (row.get('kirikeni') or '').strip():
                    translations[rid] = row['kirikeni'].strip()
                if (row.get('english_override') or '').strip():
                    english_fix[rid] = row['english_override'].strip()
                if (row.get('note') or '').strip():
                    notes[rid] = row['note'].strip()

    topic_ids = {t[0] for t in TOPICS}
    items: list[dict] = []
    topic_items: dict[str, list[str]] = {t: [] for t in topic_ids}

    for topic, block in ITEMS.items():
        assert topic in topic_ids, topic
        for line in block.strip().splitlines():
            line = line.strip()
            if not line:
                continue
            stem, _, label = (x.strip() for x in line.partition('='))
            label = english_fix.get(stem) or label or humanize(stem)
            claim(stem, topic)
            sentences = []
            for suffix in ('_sentence', '_sent'):
                if stem + suffix in audio:
                    claim(stem + suffix, stem)
                    sentences.append(stem + suffix)
            for s in EXTRA_SENTENCES.get(stem, []):
                claim(s, stem)
                sentences.append(s)
            alts = []
            for s in ALT_AUDIO.get(stem, []):
                claim(s, stem)
                alts.append(s)
            image = IMAGE_OVERRIDES.get(stem) or ('' if stem in NO_IMAGE else images.get(stem.lower(), ''))
            if image and not (IMAGE_DIR / image).exists():
                errors.append(f'{stem}: image {image} not found')
                image = ''
            item = {
                'id': stem,
                'topic': topic,
                'type': item_type(topic, label, stem),
                'english': label,
                'kirikeni': translations.get(stem, ''),
                'audio': f'assets/audio/{audio.get(stem, "")}',
                'sentences': [f'assets/audio/{audio[s]}' for s in sentences if s in audio],
                'altAudio': [f'assets/audio/{audio[s]}' for s in alts if s in audio],
                'image': f'assets/images/{image}' if image else '',
                'note': notes.get(stem, ''),
            }
            if topic == 'alphabet':
                item['glyph'] = label
            items.append(item)
            topic_items[topic].append(stem)

    for stem, (topic, label) in STANDALONE_SENTENCES.items():
        claim(stem, topic)
        items.append({
            'id': stem, 'topic': topic, 'type': 'sentence', 'english': english_fix.get(stem, label),
            'kirikeni': translations.get(stem, ''), 'audio': f'assets/audio/{audio.get(stem, "")}',
            'sentences': [], 'altAudio': [], 'image': '', 'note': notes.get(stem, ''),
        })
        topic_items[topic].append(stem)

    for vid, _, vtopic in VIDEOS:
        if vtopic is not None and vtopic not in topic_ids:
            errors.append(f'video {vid}: unknown topic {vtopic}')

    unassigned = sorted(set(audio) - set(used))
    if unassigned:
        errors.append('Unassigned audio: ' + ', '.join(unassigned))
    if errors:
        print('\n'.join(errors), file=sys.stderr)
        return 1

    topics = []
    for tid, title, subtitle, group, icon, colour in TOPICS:
        ids = topic_items[tid]
        if not (IMAGE_DIR / icon).exists():
            print(f'missing topic icon {icon}', file=sys.stderr)
            return 1
        lessons = []
        n = max(1, round(len(ids) / LESSON_SIZE))
        size = -(-len(ids) // n)
        for i in range(n):
            chunk = ids[i * size:(i + 1) * size]
            if chunk:
                lessons.append({'id': f'{tid}_{i + 1}', 'title': f'Lesson {i + 1}', 'items': chunk})
        topics.append({
            'id': tid, 'title': title, 'subtitle': subtitle, 'group': group,
            'icon': f'assets/images/{icon}', 'color': colour, 'lessons': lessons,
        })

    OUT_JSON.parent.mkdir(parents=True, exist_ok=True)
    content = {
        'version': 1,
        'groups': [{'id': g, 'title': t} for g, t in GROUPS],
        'topics': topics,
        'items': items,
        'sounds': {s: f'assets/audio/{audio[s]}' for s in sorted(UI_SOUNDS)},
        'videos': [{'id': v, 'title': t, 'topic': tp} for v, t, tp in VIDEOS],
    }
    OUT_JSON.write_text(json.dumps(content, ensure_ascii=False, indent=1), encoding='utf8')

    catalog = [{
        'id': it['id'], 'english_label': it['english'], 'kirikeni_label': it['kirikeni'],
        'topic': it['topic'], 'type': it['type'], 'audio_asset': it['audio'],
        'sentence_audio': ' '.join(it['sentences']), 'image_asset': it['image'],
    } for it in items]
    with (ROOT / 'docs' / 'media_catalog.csv').open('w', newline='', encoding='utf8') as f:
        w = csv.DictWriter(f, fieldnames=catalog[0].keys())
        w.writeheader()
        w.writerows(catalog)
    (ROOT / 'docs' / 'media_catalog.json').write_text(
        json.dumps(catalog, ensure_ascii=False, indent=2), encoding='utf8')

    if not TRANSLATIONS.exists():
        with TRANSLATIONS.open('w', newline='', encoding='utf8') as f:
            w = csv.writer(f)
            w.writerow(['id', 'topic', 'english', 'kirikeni', 'reviewed_by', 'english_override', 'note'])
            for it in items:
                w.writerow([it['id'], it['topic'], it['english'], '', '', '', ''])

    with_img = sum(1 for it in items if it['image'])
    with_sent = sum(1 for it in items if it['sentences'])
    print(f'{len(items)} items in {len(topics)} topics '
          f'({sum(len(t["lessons"]) for t in topics)} lessons); '
          f'{with_img} with pictures, {with_sent} with example sentences, '
          f'{len(translations)} with verified Kirikeni text')
    return 0


if __name__ == '__main__':
    sys.exit(main())
