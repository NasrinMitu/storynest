"use client";

import Image from "next/image";
import Link from "next/link";
import { FaFacebook, FaInstagram, FaTwitter } from "react-icons/fa";
import DemoForm from "./DemoForm";

const menu = [
  ["/", "Home"],
  ["/books", "Books"],
  ["/about", "About"],
  //["/donate", "Donate"],
];

const socials = [
  ["Facebook", "https://www.facebook.com", FaFacebook],
  ["Instagram", "https://www.instagram.com", FaInstagram],
  ["Twitter", "https://twitter.com", FaTwitter],
];

export default function Footer() {
  return (
    <footer className="border-t border-secondary-accent bg-primary-bg px-4 py-10 md:px-12 lg:px-24">
      <div className="grid gap-10 md:grid-cols-3">
        <div className="space-y-4">
          <Image src="/images/StoryNestLogo.png" alt="StoryNest" width={160} height={48} className="h-12 w-auto" />
          <p className="max-w-sm text-sm leading-relaxed">
            Storynest is your digital sanctuary for discovering and sharing captivating stories from around the world...
          </p>
          <div className="flex gap-4 text-xl">
            {socials.map(([label, href, Icon]) => (
              <a key={label} href={href} target="_blank" rel="noopener noreferrer" aria-label={label} className="hover:text-primary-accent">
                <Icon />
              </a>
            ))}
          </div>
        </div>

        <div>
          <h2 className="mb-3 text-lg font-bold">Menu</h2>
          <ul className="space-y-2 text-sm">
            {menu.map(([href, label]) => (
              <li key={href}>
                <Link href={href} className="hover:text-primary-accent">{label}</Link>
              </li>
            ))}
          </ul>
        </div>

        <div className="space-y-3">
          <h2 className="text-lg font-bold">Stay Informed</h2>
          <DemoForm message="Newsletter sign-up isn't connected yet." className="space-y-2">
            <div className="flex flex-wrap gap-2">
              <input
                type="email"
                required
                placeholder="Your email"
                aria-label="Your email"
                className="min-w-0 flex-1 rounded-full border border-muted-gray/50 bg-white px-4 py-2 text-sm"
              />
              <button type="submit" className="rounded-full bg-secondary-accent px-5 py-2 text-sm font-semibold hover:brightness-95">
                Subscribe
              </button>
            </div>
          </DemoForm>
          <div className="flex flex-wrap gap-4 text-sm">
            <Link href="/privacy" className="underline hover:text-primary-accent">Privacy Policy</Link>
            <Link href="/terms" className="underline hover:text-primary-accent">Terms and Conditions</Link>
          </div>
        </div>
      </div>
    </footer>
  );
}
