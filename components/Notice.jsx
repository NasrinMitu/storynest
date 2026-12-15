export default function Notice({ children }) {
  return (
    <p role="alert" className="mx-4 my-6 rounded-2xl bg-secondary-accent/30 p-4 text-center font-semibold md:mx-12 lg:mx-24">
      {children}
    </p>
  );
}
