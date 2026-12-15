import DemoForm from "@/components/DemoForm";

export const metadata = { title: "Donate" };

const input = "w-full rounded-lg border border-muted-gray/50 bg-white px-3 py-2";

function Field({ label, ...props }) {
  return (
    <label className="block text-sm font-semibold">
      {label}
      <input className={`${input} mt-1 font-normal`} {...props} />
    </label>
  );
}

export default function DonatePage() {
  return (
    <div className="mx-auto max-w-xl px-4 py-12">
      <h1 className="mb-6 text-center text-3xl font-bold">Support StoryNest</h1>
      <DemoForm
        message="Payments aren't connected yet. Nothing was sent and no card was charged."
        className="space-y-4 rounded-2xl bg-white p-6 shadow-lg"
      >
        <fieldset className="flex gap-6">
          <legend className="sr-only">Donation frequency</legend>
          {["Monthly", "One-time"].map((option) => (
            <label key={option} className="flex items-center gap-2 font-semibold">
              <input type="radio" name="frequency" value={option} defaultChecked={option === "Monthly"} className="accent-primary-accent" />
              {option}
            </label>
          ))}
        </fieldset>
        <Field label="Amount (USD)" type="number" min="1" step="0.01" required placeholder="10.00" />
        <Field label="Email" type="email" autoComplete="email" required />
        <Field label="Name" autoComplete="name" required />
        <Field label="Phone" type="tel" autoComplete="tel" />
        {/* Replace these with your payment provider's hosted fields before going live. */}
        <Field label="Card number" inputMode="numeric" autoComplete="cc-number" placeholder="1234 5678 9012 3456" required />
        <div className="grid grid-cols-2 gap-4">
          <Field label="Expiry" autoComplete="cc-exp" placeholder="MM/YY" required />
          <Field label="CVC" inputMode="numeric" autoComplete="cc-csc" placeholder="123" required />
        </div>
        <button type="submit" className="w-full rounded-full bg-primary-accent py-3 font-semibold text-white hover:bg-primary-accent-hover">
          Donate
        </button>
      </DemoForm>
      <section className="mt-8 rounded-2xl bg-secondary-accent/25 p-6">
        <h2 className="mb-2 text-xl font-bold">About Donations</h2>
        <p>
          Donations help StoryNest add new stories and keep the reading experience free of ads. Monthly gifts help us
          plan ahead, and one-time gifts are just as welcome.
        </p>
      </section>
    </div>
  );
}
