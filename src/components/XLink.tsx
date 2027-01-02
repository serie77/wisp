/** Link to Wisp's X account: the icon, with an optional label. */
export function XLink({ label, className = "" }: { label?: string; className?: string }) {
  return (
    <a href="https://x.com/wispagents" target="_blank" rel="noreferrer" aria-label="Wisp on X" className={`inline-flex items-center gap-2 transition hover:text-ink ${className}`}>
      <svg width="16" height="16" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M18.244 2.25h3.308l-7.227 8.26 8.502 11.24H16.17l-5.214-6.817L4.99 21.75H1.68l7.73-8.835L1.254 2.25H8.08l4.713 6.231zm-1.161 17.52h1.833L7.084 4.126H5.117z" /></svg>
      {label}
    </a>
  );
}
