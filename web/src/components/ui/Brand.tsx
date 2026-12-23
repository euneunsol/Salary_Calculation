/** 앱 아이콘 — 시계 바늘을 품은 결재 도장. */
export function BrandIcon({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 40 40" aria-hidden="true" className={className}>
      <circle cx="20" cy="20" r="17" fill="none" stroke="currentColor" strokeWidth="3" />
      <circle cx="20" cy="20" r="12" fill="none" stroke="currentColor" strokeWidth="1.5" opacity="0.45" />
      <path d="M20 11v9l6 4" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

/** 아이콘 + 워드마크. size=lg 는 로그인 화면용. */
export function BrandMark({ size = 'md' }: { size?: 'sm' | 'md' | 'lg' }) {
  const icon = { sm: 'h-7 w-7', md: 'h-9 w-9', lg: 'h-12 w-12' }[size];
  const text = { sm: 'text-lg', md: 'text-xl', lg: 'text-3xl' }[size];
  return (
    <span className="inline-flex items-center gap-2.5 text-brand-700">
      <BrandIcon className={icon} />
      <strong className={`font-wordmark tracking-tight ${text}`}>Salary Flow</strong>
    </span>
  );
}
