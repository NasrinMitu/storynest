export const metadata = { title: "About" };

export default function AboutPage() {
  return (
    <div className="mx-auto max-w-3xl space-y-6 px-4 py-12 text-lg leading-relaxed">
      <h1 className="text-3xl font-bold md:text-4xl">About StoryNest</h1>
      <p>
        StoryNest is a cozy corner of the internet where children can discover, read and fall in love with stories.
      </p>
      <h2 className="text-2xl font-bold">Our Mission</h2>
      <p>
        We want every child to have a safe place to imagine. Our stories are chosen with care, matched to age and free
        of ads, so families can simply enjoy reading together.
      </p>
      <h2 className="text-2xl font-bold">What You&apos;ll Find</h2>
      <p>
        Adventures, mysteries, fantasy and gentle bedtime tales for readers from toddlers to early teens.
      </p>
    </div>
  );
}
