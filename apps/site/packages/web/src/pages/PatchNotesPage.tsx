import { type ReactNode } from "react";
import { ClassIcon } from "@/components/ClassIcon";
import { PageHero } from "@/components/PageHero";
import { Tag } from "@/components/Tag";
import { cn } from "@/lib/cn";
import {
  PATCH_NOTES,
  PATCH_NOTE_KIND_LABELS,
  PATCH_NOTE_STATUS_LABELS,
  type PatchNote,
} from "@/lib/patchNotes";

const CLASS_CHANGE_KINDS = new Set(["ability", "talent"]);

export function PatchNotesPage() {
  const classNotes = PATCH_NOTES.filter((note) => CLASS_CHANGE_KINDS.has(note.kind));
  const glyphNotes = PATCH_NOTES.filter((note) => note.kind === "glyph");
  const itemNotes = PATCH_NOTES.filter((note) => note.kind === "item");

  const classGroups = [...new Set(classNotes.map((note) => note.wowClass))].map((wowClass) => ({
    wowClass,
    notes: classNotes.filter((note) => note.wowClass === wowClass),
  }));

  return (
    <>
      <PageHero eyebrow="Class changes" title="Patch notes" />

      <section className="grid border-b-2 border-divider md:grid-cols-[1.5fr_1fr]">
        <div className="border-b-2 border-divider p-4 md:border-r-2 md:border-b-0">
          <p className="max-w-3xl text-lg leading-[1.5]">
            The custom spells, talents, glyphs and items in Arenacraft's class changes. The list
            mirrors the client DBC overlay we ship with the launcher.
          </p>
        </div>

        <dl className="grid grid-cols-2">
          <Stat label="Class changes" value={classNotes.length} />
          <Stat label="Glyph changes" value={glyphNotes.length} />
          <Stat label="Item changes" value={itemNotes.length} />
          <Stat label="Total updates" value={PATCH_NOTES.length} />
        </dl>
      </section>

      <nav aria-label="Patch note sections" className="flex flex-wrap gap-2 border-b-2 border-divider p-4">
        <SectionLink href="#class-changes" count={classNotes.length}>
          Class changes
        </SectionLink>
        <SectionLink href="#glyph-changes" count={glyphNotes.length}>
          Glyph changes
        </SectionLink>
        <SectionLink href="#item-changes" count={itemNotes.length}>
          Item changes
        </SectionLink>
      </nav>

      <section id="class-changes" className="scroll-mt-20 border-b-2 border-divider">
        <SectionHeader index="01" title="Class changes" count={classNotes.length} />
        {classGroups.map((group) => (
          <div key={group.wowClass}>
            <div className="flex items-center gap-2 border-b border-divider bg-surface-raised px-4 py-2.5">
              <ClassIcon wowClass={group.wowClass} className="size-6" />
              <h3 className="text-[18px] leading-[1.55] font-extrabold">{group.wowClass}</h3>
              <span className="ml-auto text-xs text-ink/50">
                {group.notes.length} {group.notes.length === 1 ? "change" : "changes"}
              </span>
            </div>
            {group.notes.map((note) => (
              <PatchNoteRow key={note.id} note={note} showClass={false} />
            ))}
          </div>
        ))}
      </section>

      <section id="glyph-changes" className="scroll-mt-20 border-b-2 border-divider">
        <SectionHeader index="02" title="Glyph changes" count={glyphNotes.length} />
        {glyphNotes.length === 0 ? (
          <EmptySection>No glyph changes have been added yet.</EmptySection>
        ) : (
          glyphNotes.map((note) => <PatchNoteRow key={note.id} note={note} showClass />)
        )}
      </section>

      <section id="item-changes" className="scroll-mt-20 border-b-2 border-divider">
        <SectionHeader index="03" title="Item changes" count={itemNotes.length} />
        {itemNotes.length === 0 ? (
          <EmptySection>No new items have been added yet.</EmptySection>
        ) : (
          itemNotes.map((note) => <PatchNoteRow key={note.id} note={note} showClass />)
        )}
      </section>
    </>
  );
}

function Stat({ label, value }: { label: string; value: number }) {
  return (
    <div className="p-4 [&:nth-child(odd)]:border-r [&:nth-child(odd)]:border-divider [&:nth-child(-n+2)]:border-b [&:nth-child(-n+2)]:border-divider">
      <dt className="text-[13px] text-ink/60">{label}</dt>
      <dd className="text-[36px] leading-none font-extrabold tracking-[-0.03em]">{value}</dd>
    </div>
  );
}

function SectionLink({
  href,
  count,
  children,
}: {
  href: string;
  count: number;
  children: ReactNode;
}) {
  return (
    <a
      href={href}
      className="inline-flex items-center gap-1.5 border-2 border-divider px-2.5 py-1 text-sm font-bold text-ink/70 transition-colors hover:border-accent hover:text-ink"
    >
      {children}
      <span className="text-xs text-ink/50">{count}</span>
    </a>
  );
}

function SectionHeader({ index, title, count }: { index: string; title: string; count: number }) {
  return (
    <div className="flex flex-wrap items-end gap-x-3 gap-y-1 border-b-2 border-divider px-4 py-4">
      <p className="w-full text-xs tracking-[0.1em] text-label uppercase">{index}</p>
      <h2 className="text-[36px] leading-none font-extrabold tracking-[-0.03em]">{title}</h2>
      <span className="ml-auto pb-1 text-[13px] text-ink/60">
        {count} {count === 1 ? "update" : "updates"}
      </span>
    </div>
  );
}

function PatchNoteRow({
  note,
  showClass,
}: {
  note: PatchNote;
  showClass: boolean;
}) {
  return (
    <article className="grid gap-3 border-b border-divider px-4 py-5 last:border-b-0 md:grid-cols-[190px_1fr] md:gap-6">
      <div className="grid content-start gap-2">
        <div className="flex flex-wrap items-center gap-1.5">
          <Tag tone="outline">{PATCH_NOTE_KIND_LABELS[note.kind]}</Tag>
          <Tag tone="neutral">{PATCH_NOTE_STATUS_LABELS[note.status]}</Tag>
        </div>

        <p className="text-xs text-ink/60">
          {showClass && (
            <span className="inline-flex items-center gap-1.5">
              <ClassIcon wowClass={note.wowClass} className="size-4" />
              {note.wowClass}
            </span>
          )}
          {note.spec !== null && (
            <span className={cn(showClass && "before:content-['_·_']")}>{note.spec}</span>
          )}
        </p>

        <p className="font-mono text-[11px] leading-[1.5] break-words text-ink/40">
          {note.idLabel ?? "Spell IDs"}: {note.ids.join(", ")}
        </p>
      </div>

      <div className="grid gap-2">
        <h4 className="text-[22px] leading-tight font-extrabold tracking-[-0.015em]">{note.name}</h4>
        <p className="text-[15px] leading-[1.55]">{note.summary}</p>

        {note.changes !== undefined && (
          <ul className="grid gap-1.5">
            {note.changes.map((change) => (
              <li key={change} className="grid grid-cols-[12px_1fr] gap-2 text-sm leading-[1.45]">
                <span className="mt-[7px] size-1.5 bg-accent" aria-hidden="true" />
                {change}
              </li>
            ))}
          </ul>
        )}
      </div>
    </article>
  );
}

function EmptySection({ children }: { children: ReactNode }) {
  return <p className="px-4 py-10 text-[15px] leading-[1.55] text-ink/55">{children}</p>;
}
