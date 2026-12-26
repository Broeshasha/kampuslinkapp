"""Skill F: old Brain detail -> compact summaries. There is NOTHING to do in this database today, on purpose a skill that does nothing:
the per-student Brain tables hold only the current state (never touched), the raw Brain events are in R2 and expire there after 60 days,
and brain_nightly_runs is one small line a night without students. It watches that this stays true."""
import core

# current state or totals; a new brain_ table is reported so that somebody looks at it
KNOWN = {"brain_skill_state", "brain_card_memory", "brain_settings", "brain_notif_hints", "brain_student_params", "brain_nightly_runs", "brain_shadow_totals"}


class Brain(core.Skill):
    name, title, order, has_work = "slim_brain", "F Brain history", 30, False

    def note(self, ctx):
        rows = ctx.db.tx("select c.relname || ' ' || pg_total_relation_size(c.oid) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname like 'brain\\_%'")
        size = {x.split()[0]: int(x.split()[1]) for x in rows}
        new = sorted(set(size) - KNOWN)
        return f"no old detail in the database, nothing to do ({core.mb(sum(size.values()))} current state)" + (f"; new tables to look at: {', '.join(new)}" if new else "")


SKILL = Brain()
