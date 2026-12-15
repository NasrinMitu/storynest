// Each story page reuses the book's cover as its illustration.
// Swap any `illustration` path for dedicated page art when you have it.
const book = (id, title, author, category, image, description, texts, featured = true) => ({
  id,
  title,
  author,
  category,
  image,
  description,
  featured,
  pages: texts.map((text) => ({ text, illustration: image })),
});

const night = (id, title, author, description, texts) =>
  book(id, title, author, "Nighttime Stories", `/images/book${id}.png`, description, texts, false);

export const books = [
  book(1, "The Magical Treehouse", "Emma Bright", "Adventure", "/images/book1.png",
    "A hidden treehouse opens its door to a new adventure every time the leaves rustle.",
    [
      "Mia found the ladder on a windy Tuesday, tucked behind the oldest oak in the garden.",
      "At the top was a little round door. It creaked open before she could even knock.",
      "Inside, every window showed a different land: snowy hills, sunny seas, and a sky full of kites.",
      "Mia chose the kites. “I'll be home for supper,” she promised, and stepped through.",
    ]),
  book(2, "Whispering Woods Mystery", "Oliver Green", "Mystery", "/images/book1.png",
    "Someone in the woods is whispering after dark, and Theo means to find out who.",
    [
      "Every evening, the trees behind Theo's house seemed to whisper his name.",
      "He packed a torch, a notebook and two oat biscuits, and followed the sound.",
      "Under a mossy stump he found a family of hedgehogs, chattering away about bedtime.",
      "Theo wrote “Case closed” in his notebook and left them one of the biscuits.",
    ]),
  book(3, "Journey to the Starfish Planet", "Nora Blue", "Science Fiction", "/images/book3.png",
    "A cardboard rocket carries two friends to a planet where the stars live in the sea.",
    [
      "Ravi and Zuzu built a rocket from three boxes and a great deal of tape.",
      "Three, two, one! They zoomed past the moon and splashed down on a bright orange planet.",
      "Starfish as big as sofas waved hello and offered them a ride across the glowing sea.",
      "When it was time to go, one tiny starfish gave Zuzu a shell that still hums at night.",
    ]),
  book(4, "The Grumpy Dragon's Gold", "Henry Flame", "Fantasy", "/images/book4.png",
    "A dragon who will not share discovers something shinier than gold.",
    [
      "Grumbold the dragon sat on his gold and growled at anyone who came near.",
      "One rainy day, a small girl named Pip asked if she could shelter in his cave.",
      "She told jokes until Grumbold snorted smoke rings from laughing.",
      "That night he gave her a coin. A friend, he decided, was worth far more than a pile.",
    ]),
  book(5, "The Cloud Napper's Secret", "Luna Ray", "Fantasy", "/images/book5.png",
    "Who naps on the clouds, and what happens when the sky needs to wake them?",
    [
      "High above the village lived Nim, who napped on the softest cloud in the sky.",
      "Nim had a secret: whenever Nim dreamed, the cloud took the shape of the dream.",
      "Children below saw rabbits, teapots and whales drifting slowly by.",
      "So if you spot a sleepy-looking cloud, whisper. Someone is making it just for you.",
    ]),
  book(6, "Adventures of Pip the Squirrel", "Luna Ray", "Fantasy", "/images/book6.png",
    "Pip has lost every single acorn, and winter is on the way.",
    [
      "Pip buried forty acorns and forgot where he put every one of them.",
      "He searched the pond, the hedge and the badger's front step.",
      "In spring, forty tiny oak shoots popped up across the meadow.",
      "“I didn't lose them,” said Pip proudly. “I planted a forest.”",
    ]),
  book(7, "Princess Luna and the Moonstone", "Luna Ray", "Fantasy", "/images/book7.png",
    "When the moon goes dim, a brave princess sets out to restore its glow.",
    [
      "One night the moon shone so faintly that the owls bumped into trees.",
      "Princess Luna took the silver moonstone and climbed the tallest tower in the kingdom.",
      "She held it high and sang the song her grandmother had taught her.",
      "The moon blinked, brightened and smiled, and the owls flew safely home.",
    ]),
  book(8, "Barnaby's Big Day Out", "Luna Ray", "Fantasy", "/images/book8.png",
    "A very small bear takes a very big trip into town.",
    [
      "Barnaby the bear had never been farther than the end of his own path.",
      "Today he put on his red scarf and caught the yellow bus all the way to town.",
      "He saw a fountain, a bakery and a dog wearing boots.",
      "It was the best day ever, and the best part was coming home to tell Mum.",
    ]),
  night(9, "Goodnight, Little Lantern", "Mira Vale",
    "A lantern bids goodnight to the whole garden before dimming its own light.",
    [
      "The little lantern woke as the sun went down behind the gate.",
      "“Goodnight, roses. Goodnight, snails. Goodnight, watering can.”",
      "When every corner was tucked in, the lantern yawned and glowed soft and low.",
    ]),
  night(10, "The Moon Who Couldn't Sleep", "Jonah Reed",
    "The moon tries everything to fall asleep, until a child offers a lullaby.",
    [
      "The moon tossed and turned on a pillow of clouds.",
      "He counted stars, but lost his place somewhere after a hundred.",
      "Then a little girl hummed from her window, and the moon closed one eye, then the other.",
    ]),
  night(11, "Teddy's Midnight Picnic", "Clara Finch",
    "Teddy bears tiptoe out for honey sandwiches under the stars.",
    [
      "When the clock struck twelve, Teddy slid quietly off the bed.",
      "His friends were waiting on the rug with honey sandwiches and thimbles of milk.",
      "They packed up every crumb before morning, so that nobody would ever know.",
      "Well, nearly every crumb.",
    ]),
  night(12, "The Sleepy Lighthouse", "Sam Harbor",
    "An old lighthouse keeps watch until the last little boat is home.",
    [
      "The old lighthouse blinked over the dark water. One boat, two boats, three.",
      "But where was the little green boat? The lighthouse stretched its beam as far as it could.",
      "There it came, bobbing home. Now the harbour could sleep.",
    ]),
  night(13, "Starlight Blanket", "Ivy Moss",
    "Grandma stitches a quilt with one star for every happy memory.",
    [
      "Grandma sewed by the window while the evening turned blue.",
      "“This star is for your first puddle,” she said. “This one is for your wobbly tooth.”",
      "Wrapped in all those stars, Ollie felt warm right down to his toes.",
    ]),
  night(14, "Where Do Fireflies Go?", "Theo Lark",
    "Bela follows the last firefly to find out where the little lights rest.",
    [
      "One by one, the fireflies blinked out across the meadow.",
      "Bela followed the very last one to a bed of tall, feathery grass.",
      "There they all were, snoozing and softly glowing. Bela tiptoed back to her own bed.",
    ]),
  night(15, "The Dreamtime Train", "Ada Quill",
    "All aboard for gentle stops at Pillow Hill and Blanket Bay.",
    [
      "Toot, toot! The Dreamtime Train pulled up right beside the bed.",
      "First stop, Pillow Hill, where the sheep were too sleepy to be counted.",
      "Next stop, Blanket Bay, where the waves whispered hush, hush, hush.",
      "Last stop: morning. See you there.",
    ]),
  night(16, "Hush, Little Owl", "Rosa Fern",
    "A young owl learns that even night birds need quiet cuddles.",
    [
      "Little Owl wanted to hoot all night long.",
      "Mama Owl wrapped him in her wing and asked him to listen: wind, leaves, a faraway stream.",
      "He listened so carefully that he forgot to hoot, and drifted off to sleep.",
    ]),
];

export const featuredBooks = books.filter((b) => b.featured);
export const nighttimeBooks = books.filter((b) => !b.featured);
export const getBookById = (id) => books.find((b) => String(b.id) === String(id));
