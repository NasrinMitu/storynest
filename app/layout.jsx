import "./globals.css";

export const metadata = {
  title: { default: "StoryNest", template: "%s | StoryNest" },
  description: "A cozy children's eBook store and reader.",
};

export default function RootLayout({ children }) {
  return (
    <html lang="en">
      <body className="antialiased">{children}</body>
    </html>
  );
}
