import { useEffect } from "react";
import { useLocation } from "react-router-dom";
import { ClassIcon } from "@/components/ClassIcon";
import { PATCH_NOTES } from "@/lib/patchNotes";

export function PatchNotesPage() {
  const { hash } = useLocation();

  useEffect(() => {
    // On a direct visit, React may render the target after the browser tries to scroll.
    if (hash) document.getElementById(hash.slice(1))?.scrollIntoView();
  }, [hash]);

  return (
    <>
      <header className="border-b-2 border-divider px-5 py-8 sm:px-8 sm:py-10">
        <h1 className="text-5xl leading-none font-extrabold tracking-tight sm:text-6xl">
          Patch notes
        </h1>
        <p className="mt-3 max-w-[65ch] text-ink/75">
          These notes cover the cumulative gameplay changes in Arenacraft compared with stock
          Wrath of the Lich King (3.3.5a).
        </p>
      </header>

      <div className="border-b-2 border-divider md:grid md:grid-cols-[14rem_minmax(0,1fr)]">
        <div className="border-b border-divider md:border-r md:border-b-0">
          <nav aria-label="On this page" className="px-5 py-5 md:sticky md:top-20 md:px-6">
            <p className="mb-2 text-sm text-ink/60">On this page</p>
            <ul className="space-y-1">
              {PATCH_NOTES.map((section) => (
                <li key={section.id}>
                  <a
                    href={`#${section.id}`}
                    className="inline-flex items-center gap-2 py-1 font-bold underline decoration-ink/40 underline-offset-4 hover:decoration-accent"
                  >
                    {section.wowClass && <ClassIcon wowClass={section.wowClass} className="size-5" />}
                    {section.title}
                  </a>
                </li>
              ))}
            </ul>
          </nav>
        </div>

        <div className="px-5 sm:px-8">
          {PATCH_NOTES.map((section) => (
            <section
              key={section.id}
              className="scroll-mt-20 border-b border-divider py-7 last:border-b-0 sm:py-9"
              id={section.id}
              aria-labelledby={`${section.id}-title`}
              tabIndex={-1}
            >
              <h2
                id={`${section.id}-title`}
                className="flex flex-wrap items-center gap-x-3 gap-y-2 text-3xl leading-tight font-extrabold tracking-tight sm:text-4xl"
              >
                <span className="inline-flex items-center gap-3">
                  {section.wowClass && (
                    <ClassIcon wowClass={section.wowClass} className="size-8 shrink-0" />
                  )}
                  {section.title}
                </span>
                {section.redesign && (
                  <span className="rounded-full bg-sky-400/10 px-2.5 py-1 text-xs font-bold tracking-normal text-sky-300">
                    Redesign
                  </span>
                )}
              </h2>

              <div className="mt-5 max-w-[72ch] space-y-7">
                {section.designNote && (
                  <div className="border-l-4 border-sky-400 bg-sky-400/10 px-4 py-3 text-sky-100">
                    <h3 className="mb-1 text-sm font-bold text-sky-300">Design note</h3>
                    <p className="leading-relaxed">{section.designNote}</p>
                  </div>
                )}

                {section.groups.map((group) => (
                  <div key={group.title}>
                    <h3 className="mb-2 border-b border-divider pb-2 text-xl font-extrabold">
                      {group.title}
                    </h3>
                    <ul className="list-disc space-y-3 pl-5 leading-relaxed text-ink/85 marker:text-ink/45">
                      {group.changes.map((change) => (
                        <li key={change.name}>
                          <strong className="text-ink">{change.name}:</strong> {change.text}
                          {change.details && (
                            <ul className="mt-1 list-[circle] space-y-1 pl-5">
                              {change.details.map((detail) => (
                                <li key={detail}>{detail}</li>
                              ))}
                            </ul>
                          )}
                        </li>
                      ))}
                    </ul>
                  </div>
                ))}
              </div>
            </section>
          ))}
        </div>
      </div>
    </>
  );
}
