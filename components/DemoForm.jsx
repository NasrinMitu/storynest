"use client";

import { useState } from "react";

// A form with no backend yet: it validates, sends nothing and says so.
export default function DemoForm({ children, message, className }) {
  const [sent, setSent] = useState(false);

  return (
    <form
      className={className}
      onSubmit={(e) => {
        e.preventDefault();
        setSent(true);
      }}
      onChange={() => setSent(false)}
    >
      {children}
      <p role="status" className="text-sm font-semibold text-primary-accent-hover empty:hidden">
        {sent ? message : ""}
      </p>
    </form>
  );
}
