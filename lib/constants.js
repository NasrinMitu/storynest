export const CATEGORIES = [
  "Adventure",
  "Mystery",
  "Science Fiction",
  "Fantasy",
  "Nighttime Stories",
  "Animals",
  "Friendship",
  "Educational",
  "Fairy Tales",
];

export const AGE_LEVELS = {
  1: { name: "Toddler Stories", ages: "1-3" },
  2: { name: "Preschool Stories", ages: "3-5" },
  3: { name: "Early Readers", ages: "6-8" },
  4: { name: "Middle Grade", ages: "9-11" },
  5: { name: "Early Teen", ages: "12-14" },
};

export const PLACEHOLDER_COVER = "/images/BirdCharacter.png";

// Book layout templates. The keys are what is stored in books.template.
export const TEMPLATES = {
  split: { name: "Storybook Split", subtitle: "Text on the left, illustration on the right" },
  double_image: { name: "Open Spread", subtitle: "Two illustrated pages side by side" },
  full_image: { name: "Cinema Spread", subtitle: "One full-screen image per page" },
};
export const DEFAULT_TEMPLATE = "split";
export const normalizeTemplate = (t) => (typeof t === "string" && Object.hasOwn(TEMPLATES, t) ? t : DEFAULT_TEMPLATE);
