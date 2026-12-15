-- Optional: loads the 16 starter books (covers/pages point at /images/*.png in public/).
-- Run after schema.sql. Run it ONCE (running it twice creates duplicates). Skip it to start empty.
begin;
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$The Magical Treehouse$q$, $q$Emma Bright$q$, $q$Adventure$q$, 3, $q$A hidden treehouse opens its door to a new adventure every time the leaves rustle.$q$, $q$/images/book1.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Mia found the ladder on a windy Tuesday, tucked behind the oldest oak in the garden.$q$, $q$/images/book1.png$q$),
  (2, $q$At the top was a little round door. It creaked open before she could even knock.$q$, $q$/images/book1.png$q$),
  (3, $q$Inside, every window showed a different land: snowy hills, sunny seas, and a sky full of kites.$q$, $q$/images/book1.png$q$),
  (4, $q$Mia chose the kites. “I'll be home for supper,” she promised, and stepped through.$q$, $q$/images/book1.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Whispering Woods Mystery$q$, $q$Oliver Green$q$, $q$Mystery$q$, 4, $q$Someone in the woods is whispering after dark, and Theo means to find out who.$q$, $q$/images/book1.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Every evening, the trees behind Theo's house seemed to whisper his name.$q$, $q$/images/book1.png$q$),
  (2, $q$He packed a torch, a notebook and two oat biscuits, and followed the sound.$q$, $q$/images/book1.png$q$),
  (3, $q$Under a mossy stump he found a family of hedgehogs, chattering away about bedtime.$q$, $q$/images/book1.png$q$),
  (4, $q$Theo wrote “Case closed” in his notebook and left them one of the biscuits.$q$, $q$/images/book1.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Journey to the Starfish Planet$q$, $q$Nora Blue$q$, $q$Science Fiction$q$, 4, $q$A cardboard rocket carries two friends to a planet where the stars live in the sea.$q$, $q$/images/book3.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Ravi and Zuzu built a rocket from three boxes and a great deal of tape.$q$, $q$/images/book3.png$q$),
  (2, $q$Three, two, one! They zoomed past the moon and splashed down on a bright orange planet.$q$, $q$/images/book3.png$q$),
  (3, $q$Starfish as big as sofas waved hello and offered them a ride across the glowing sea.$q$, $q$/images/book3.png$q$),
  (4, $q$When it was time to go, one tiny starfish gave Zuzu a shell that still hums at night.$q$, $q$/images/book3.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$The Grumpy Dragon's Gold$q$, $q$Henry Flame$q$, $q$Fantasy$q$, 3, $q$A dragon who will not share discovers something shinier than gold.$q$, $q$/images/book4.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Grumbold the dragon sat on his gold and growled at anyone who came near.$q$, $q$/images/book4.png$q$),
  (2, $q$One rainy day, a small girl named Pip asked if she could shelter in his cave.$q$, $q$/images/book4.png$q$),
  (3, $q$She told jokes until Grumbold snorted smoke rings from laughing.$q$, $q$/images/book4.png$q$),
  (4, $q$That night he gave her a coin. A friend, he decided, was worth far more than a pile.$q$, $q$/images/book4.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$The Cloud Napper's Secret$q$, $q$Luna Ray$q$, $q$Fantasy$q$, 3, $q$Who naps on the clouds, and what happens when the sky needs to wake them?$q$, $q$/images/book5.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$High above the village lived Nim, who napped on the softest cloud in the sky.$q$, $q$/images/book5.png$q$),
  (2, $q$Nim had a secret: whenever Nim dreamed, the cloud took the shape of the dream.$q$, $q$/images/book5.png$q$),
  (3, $q$Children below saw rabbits, teapots and whales drifting slowly by.$q$, $q$/images/book5.png$q$),
  (4, $q$So if you spot a sleepy-looking cloud, whisper. Someone is making it just for you.$q$, $q$/images/book5.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Adventures of Pip the Squirrel$q$, $q$Luna Ray$q$, $q$Fantasy$q$, 3, $q$Pip has lost every single acorn, and winter is on the way.$q$, $q$/images/book6.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Pip buried forty acorns and forgot where he put every one of them.$q$, $q$/images/book6.png$q$),
  (2, $q$He searched the pond, the hedge and the badger's front step.$q$, $q$/images/book6.png$q$),
  (3, $q$In spring, forty tiny oak shoots popped up across the meadow.$q$, $q$/images/book6.png$q$),
  (4, $q$“I didn't lose them,” said Pip proudly. “I planted a forest.”$q$, $q$/images/book6.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Princess Luna and the Moonstone$q$, $q$Luna Ray$q$, $q$Fantasy$q$, 3, $q$When the moon goes dim, a brave princess sets out to restore its glow.$q$, $q$/images/book7.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$One night the moon shone so faintly that the owls bumped into trees.$q$, $q$/images/book7.png$q$),
  (2, $q$Princess Luna took the silver moonstone and climbed the tallest tower in the kingdom.$q$, $q$/images/book7.png$q$),
  (3, $q$She held it high and sang the song her grandmother had taught her.$q$, $q$/images/book7.png$q$),
  (4, $q$The moon blinked, brightened and smiled, and the owls flew safely home.$q$, $q$/images/book7.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Barnaby's Big Day Out$q$, $q$Luna Ray$q$, $q$Fantasy$q$, 3, $q$A very small bear takes a very big trip into town.$q$, $q$/images/book8.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Barnaby the bear had never been farther than the end of his own path.$q$, $q$/images/book8.png$q$),
  (2, $q$Today he put on his red scarf and caught the yellow bus all the way to town.$q$, $q$/images/book8.png$q$),
  (3, $q$He saw a fountain, a bakery and a dog wearing boots.$q$, $q$/images/book8.png$q$),
  (4, $q$It was the best day ever, and the best part was coming home to tell Mum.$q$, $q$/images/book8.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Goodnight, Little Lantern$q$, $q$Mira Vale$q$, $q$Nighttime Stories$q$, 2, $q$A lantern bids goodnight to the whole garden before dimming its own light.$q$, $q$/images/book9.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$The little lantern woke as the sun went down behind the gate.$q$, $q$/images/book9.png$q$),
  (2, $q$“Goodnight, roses. Goodnight, snails. Goodnight, watering can.”$q$, $q$/images/book9.png$q$),
  (3, $q$When every corner was tucked in, the lantern yawned and glowed soft and low.$q$, $q$/images/book9.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$The Moon Who Couldn't Sleep$q$, $q$Jonah Reed$q$, $q$Nighttime Stories$q$, 2, $q$The moon tries everything to fall asleep, until a child offers a lullaby.$q$, $q$/images/book10.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$The moon tossed and turned on a pillow of clouds.$q$, $q$/images/book10.png$q$),
  (2, $q$He counted stars, but lost his place somewhere after a hundred.$q$, $q$/images/book10.png$q$),
  (3, $q$Then a little girl hummed from her window, and the moon closed one eye, then the other.$q$, $q$/images/book10.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Teddy's Midnight Picnic$q$, $q$Clara Finch$q$, $q$Nighttime Stories$q$, 2, $q$Teddy bears tiptoe out for honey sandwiches under the stars.$q$, $q$/images/book11.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$When the clock struck twelve, Teddy slid quietly off the bed.$q$, $q$/images/book11.png$q$),
  (2, $q$His friends were waiting on the rug with honey sandwiches and thimbles of milk.$q$, $q$/images/book11.png$q$),
  (3, $q$They packed up every crumb before morning, so that nobody would ever know.$q$, $q$/images/book11.png$q$),
  (4, $q$Well, nearly every crumb.$q$, $q$/images/book11.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$The Sleepy Lighthouse$q$, $q$Sam Harbor$q$, $q$Nighttime Stories$q$, 2, $q$An old lighthouse keeps watch until the last little boat is home.$q$, $q$/images/book12.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$The old lighthouse blinked over the dark water. One boat, two boats, three.$q$, $q$/images/book12.png$q$),
  (2, $q$But where was the little green boat? The lighthouse stretched its beam as far as it could.$q$, $q$/images/book12.png$q$),
  (3, $q$There it came, bobbing home. Now the harbour could sleep.$q$, $q$/images/book12.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Starlight Blanket$q$, $q$Ivy Moss$q$, $q$Nighttime Stories$q$, 2, $q$Grandma stitches a quilt with one star for every happy memory.$q$, $q$/images/book13.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Grandma sewed by the window while the evening turned blue.$q$, $q$/images/book13.png$q$),
  (2, $q$“This star is for your first puddle,” she said. “This one is for your wobbly tooth.”$q$, $q$/images/book13.png$q$),
  (3, $q$Wrapped in all those stars, Ollie felt warm right down to his toes.$q$, $q$/images/book13.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Where Do Fireflies Go?$q$, $q$Theo Lark$q$, $q$Nighttime Stories$q$, 2, $q$Bela follows the last firefly to find out where the little lights rest.$q$, $q$/images/book14.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$One by one, the fireflies blinked out across the meadow.$q$, $q$/images/book14.png$q$),
  (2, $q$Bela followed the very last one to a bed of tall, feathery grass.$q$, $q$/images/book14.png$q$),
  (3, $q$There they all were, snoozing and softly glowing. Bela tiptoed back to her own bed.$q$, $q$/images/book14.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$The Dreamtime Train$q$, $q$Ada Quill$q$, $q$Nighttime Stories$q$, 2, $q$All aboard for gentle stops at Pillow Hill and Blanket Bay.$q$, $q$/images/book15.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Toot, toot! The Dreamtime Train pulled up right beside the bed.$q$, $q$/images/book15.png$q$),
  (2, $q$First stop, Pillow Hill, where the sheep were too sleepy to be counted.$q$, $q$/images/book15.png$q$),
  (3, $q$Next stop, Blanket Bay, where the waves whispered hush, hush, hush.$q$, $q$/images/book15.png$q$),
  (4, $q$Last stop: morning. See you there.$q$, $q$/images/book15.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Hush, Little Owl$q$, $q$Rosa Fern$q$, $q$Nighttime Stories$q$, 2, $q$A young owl learns that even night birds need quiet cuddles.$q$, $q$/images/book16.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Little Owl wanted to hoot all night long.$q$, $q$/images/book16.png$q$),
  (2, $q$Mama Owl wrapped him in her wing and asked him to listen: wind, leaves, a faraway stream.$q$, $q$/images/book16.png$q$),
  (3, $q$He listened so carefully that he forgot to hoot, and drifted off to sleep.$q$, $q$/images/book16.png$q$)
) as v(n, t, i);
commit;
