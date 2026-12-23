/** 매칭되는 경로가 없을 때 보여 주는 화면. */
export function NotFound() {
  return (
    <section className="rounded-2xl border border-dashed border-hairline bg-paper p-8">
      <p className="text-xs font-medium uppercase tracking-wide text-ink-soft">404</p>
      <h1 className="mt-1 text-lg font-semibold text-ink">페이지를 찾을 수 없습니다</h1>
      <p className="mt-2 text-sm text-ink-soft">주소를 다시 확인해주세요.</p>
    </section>
  );
}
