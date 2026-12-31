# ABOUTME: What each perl builtin does to memory and the world, and so how the producer
# ABOUTME: places it: on the control chain, and (if it writes) as a memory version.

use v5.42.0;
use utf8;

package B::SoN::EffectTable;

use SoN ();

# ONE TABLE, WHERE THERE WERE EIGHT. The audit of 2026-11-19 (REPORT.md 2.3):
# "Builtins are decided one at a time with no effect table in the producer."
# SoN::FromOptree held seven sets (%GLOBAL_STATE_BUILTIN, %HANDLE_MEMORY_BUILTIN,
# %HANDLE_READ_BUILTIN, %STACK_READ_BUILTIN, %HANDLE_SELECT_BUILTIN,
# %HANDLER_BUILTIN, %VARIABLE_STATE_READ_BUILTIN), each added the day one
# builtin was found off the chain, and SoN::Verify an eighth (%WRITES) saying
# what the seven should have said. A builtin in none of them was an effect
# only in void context: `my $ok = open(...)`, `return bless {}, $c`,
# `mkdir($d) or die` rode a value edge and ran at first use, or never.
#
# KEYED BY PERL OP NAME (`prtf` is printf, `dofile` is `do FILE`): it is what
# the walk has in hand, and it is the `name` a builtin Call carries on the wire.
#
# THREE FACTS PER BUILTIN, all about perl, none about a consumer:
#
#   writes   it changes memory or the world: a variable, an object's class,
#            a handle's position, the file system, a process. It runs where
#            it stands, once, whatever context its value is in.
#   reads    its VALUE is of state a write may change, named by where the
#            state lives: `handle`, `stack`, `variable`, `object-class`,
#            `external` (the file system, the time of day), `clock`.
#   version  it is a version of memory: the wire's builtin Call carries the
#            memory it follows as its last input (`memory_input`) and a later
#            read names it. Only for a write a read IN THIS GRAPH can see --
#            %INC and the subs a require compiles, a handle's buffer, a tie,
#            whatever a __WARN__ handler stores.
#
# AND WHAT FOLLOWS FROM THEM, in one place (the two subs the walk calls):
#
#   on_chain(name)    writes, or reads `handle` / `stack` / `variable` state:
#                     pinned to the control chain IN EVERY CONTEXT.
#   is_version(name)  the `version` column.
#
# WHAT IS NOT HERE, and why:
#   - push, pop, shift, unshift, splice, delete, each, keys, values, chomp,
#     chop, undef, local, s///, tr///, print, say, die, exit
#     and every sub call: each has its own handler or node kind that places
#     it. Their rows are in %OWN_HANDLER so that `writes` answers for them
#     (SoN::Verify asks), and on_chain leaves them to their handlers.
#   - `external` reads (localtime, -e, stat): reads of changeable state that take
#     no memory input yet. They are listed, flagged by the verifier
#     (read-unversioned:external), and wait for wire v2's `mem_in`.
#
# AN `object-class` READ NAMES ITS VERSION (reads_at_version): `ref`,
# `blessed` and `reftype` take the memory they read as their last input, the
# way a Count or a Subscript does, and float. `bless` is the version after it.
# Without the pair, `bless $h, "K"; print ref($h)` and `my $r = ref($h); bless
# $h, "K"; print $r` were one wire (K and HASH).

my %ROW;

sub _rows ( $fact, @names ) {
    for my $name (@names) {
        $ROW{$name} = { ( $ROW{$name} // {} )->%*, $fact->%* };
    }
    return;
}

# --- writes the world: files, directories, processes ------------------------
# A VERSION: a file test, a stat or a $! read after it reads the world (and
# errno) it left. Not one, `mkdir $d unless -d $d; die "$!" unless -d $d` read
# both -d and $! at the memory before the mkdir and ran them above it.
_rows { writes => 1, version => 1 }, qw(
    open close binmode prtf read sysread syswrite sysopen sysseek seek getc truncate flock
    opendir readdir closedir rewinddir seekdir open_dir
    chdir chroot mkdir rmdir unlink rename link symlink chmod chown utime umask
    system exec fork wait waitpid kill sleep alarm setpgrp setpriority syscall
    socket connect bind listen accept shutdown send recv pipe_op sockpair ssockopt
    dbmopen dbmclose fcntl ioctl
);

# --- writes memory this graph's reads may see --------------------------------
# bless changes what `ref` and method dispatch answer for the object; srand
# what the next rand answers; formline the format accumulator; reset and study
# the variables they name; lock, weaken and unweaken the referent's flags;
# vec in lvalue form is a store handled as one, in rvalue form a pure read.
_rows { writes => 1 }, qw(srand formline reset study lock weaken unweaken);
# A rand ADVANCES THE RANDOM STREAM the next rand reads, and srand reseeds:
# floating, `srand(42); $a = rand; srand(42); $b = rand` named one version
# for both rands and nothing put them after their srands (final audit 4.10).
_rows { writes => 1 }, qw(rand);
# A COMMAND may do anything outside the program, its output read or not.
_rows { writes => 1 }, qw(backtick);

# A BLESS IS A STORE TO THE REFERENT'S CLASS, and `ref`, `blessed` and
# `reftype` in this graph read it: a version, so a read after it names it.
_rows { writes => 1, version => 1 }, qw(bless);

# A GLOBAL-STATE OP ALSO ADVANCES MEMORY: `require X; X->import(...)` must not
# be reordered, and nothing but the memory chain says so. tie and untie change
# what every later read of the variable does.
_rows { writes => 1, version => 1 }, qw(require dofile tie untie);

# A HANDLE'S BUFFER AND POSITION are memory the next read of the handle sees.
_rows { writes => 1, version => 1 }, qw(open close);
_rows { writes => 1, version => 1, reads => 'handle' }, qw(readline eof);
_rows { reads => 'handle' }, qw(tell);

# `select FH` changes which handle a bare print writes to (the four-argument
# form is the op `sselect`, which waits and changes nothing here).
_rows { writes => 1 }, qw(select);

# `overload_binop` is the walk's `+ - *` of what may be an object whose class
# overloads it by method name: it may call that method, which may do anything.
_rows { writes => 1, version => 1 }, qw(overload_binop);
# A WARN IS OUTPUT, and its __WARN__ handler is code that may store.
_rows { writes => 1, version => 1 }, qw(warn);

# --- reads state that WHEN decides -------------------------------------------
_rows { reads => 'stack' },    qw(caller);
_rows { reads => 'variable' }, qw(pos);    # (its lvalue form is a store's target: see on_chain)
# (`reftype_of_ref` is the walk's name for `ref \$x`: the kind of thing $x holds)
_rows { reads => 'object-class' }, qw(ref reftype blessed reftype_of_ref);
# THE CLOCK a sleep moves: `time` is read where it stands, on the chain.
_rows { reads => 'clock' }, qw(time);
# (`sub_defined` is the walk's name for `defined &{EXPR}`: a sub the stash
# holds then -- a glob assignment may have made it)
_rows { reads => 'external' }, qw(
    sub_defined
    localtime gmtime glob tied tms getlogin
    stat lstat readlink fileno telldir
    ftis ftsize ftdir ftfile ftlink ftzero ftchr ftmtime fteread fteexec
);

_rows { reads => 'external' }, qw(
    ftatime ftbinary ftblk ftctime fteowned ftewrite ftpipe ftrexec ftrowned ftrread
    ftrwrite ftsgid ftsock ftsuid ftsvtx fttext fttty getsockname getpeername gsockopt
);
_rows { writes => 1, version => 1, reads => 'handle' }, qw(rcatline);
# the four-argument select waits: the world's clock moves
_rows { writes => 1 }, qw(sselect);

# --- dies on a value out of its domain ---------------------------------------
# `log(0)`, `sqrt(-1)`: perl dies ("Can't take log of 0"). On the chain in
# every context, as a division that may fault is: floating and unused it was
# dropped, and the program ran on (audit 2026-11-22).
_rows { faults => 1 }, qw(log sqrt);

# --- pure: the value is of the operands alone, and nothing is changed --------
# A ROW, NOT A DEFAULT: a builtin with no row at all is taken to write
# (writes) and refused by the walk (known), so a new one cannot float by
# omission (audit 2026-11-22: the table was an allow-list). sprintf is pure
# for a constant format without `%n` only (format_stores).
my %PURE = map { $_ => 1 } qw(
    substr index rindex uc ucfirst lc lcfirst fc quotemeta sprintf join pack unpack
    reverse refaddr is_weak is_bool is_tainted abs int sin cos atan2 exp ceil floor
    chr ord hex oct crypt prototype runcv anonconst
);

# --- placed by their own handlers (see WHAT IS NOT HERE) ---------------------
my %OWN_HANDLER = map { $_ => 1 } qw(
    push pop shift unshift splice delete each undef local chomp chop
    print say die exit eval set_arylen vec write
    subst preinc predec postinc postdec i_preinc i_predec i_postinc i_postdec
    lvref lvavref lvrefslice substr_left
);
# (a container op that is the memory version after it, as a bless is: its
# Call carries mem_out -- SoN::Verify asks)
my %OWN_VERSION = map { $_ => 1 } qw(push pop shift unshift splice);
# AND KNOWN, placed by their own handlers, writing nothing this table says:
# a read of a container or a list, a call, a block run per item.
my %ELSEWHERE = map { $_ => 1 } qw(
    keys values aeach akeys avalues sort split entersub arylen
    grepstart mapstart allstart anystart coreargs custom
);






# The state classes a read of which is ORDERED BY CONTROL on this wire: a
# handle's position, the call stack, a variable's pos(). An object-class read
# names its version instead (reads_at_version); an external one floats, and
# is the verifier's to count. The clock is ordered: sleep moves it.
my %ORDERED_READ = map { $_ => 1 } qw(handle stack variable clock);





# reads_its_operands($name) -> true for an op perl flags its operands OPf_MOD
# (`padsv sM`) though it only reads them: sprintf, printf, and the builtin::
# functions that are ops (measured, `builtin::blessed($o)` is `padsv sM`).
# weaken/unweaken are absent: they change the reference they are given.
# (printf's and sprintf's `%n` stores into its argument: the walk refuses a
# format holding it, and pins a format it cannot read -- format_stores)
my %READS_ITS_OPERANDS = map { $_ => 1 } qw(
    sprintf prtf
    is_bool blessed refaddr reftype is_weak ceil floor stringify is_tainted
);





# pushes_new_value($op) -> true when what the op pushes is a value of its own
# -- its TARG, a new reference, an immortal yes/no/undef, a constant -- and
# not an SV of the program that a later operand could store (fifth final
# audit, Q2-Q5). THE DEFAULT IS "HANDS ON": an op with no row may push a
# variable, an element, a magical value (`$1`, an lvalue substr, `$#a`), or a
# list of them (`x`, `reverse`, a `do` block), read when its consumer runs.
my %NEW_VALUE = map { $_ => 1 } qw(
    const undef add subtract multiply divide modulo pow negate abs int sqrt sin cos exp log atan2 hex oct
    i_add i_subtract i_multiply i_divide i_modulo i_negate
    concat stringify length index rindex ord chr lc uc lcfirst ucfirst fc quotemeta sprintf join crypt
    lt gt le ge eq ne ncmp slt sgt sle sge seq sne scmp i_lt i_gt i_le i_ge i_eq i_ne i_ncmp not xor
    bit_and bit_or bit_xor nbit_and nbit_or nbit_xor sbit_and sbit_or sbit_xor complement ncomplement scomplement
    left_shift right_shift defined ref refaddr reftype blessed exists is_bool is_weak ceil floor
    srefgen refgen anonlist anonhash anoncode emptyavhv postinc postdec i_postinc i_postdec
    time localtime gmtime rand srand wantarray caller pack unpack match qr split readline
    schomp schop chomp chop trans transr range flop keys mapwhile push unshift subst gv rv2gv av2arylen stub
    entereval require dofile backtick readpipe print say prtf glob
);

# may_push_readonly($op) -> true when the op may push perl's immortal yes,
# no or undef (PL_sv_yes/no/undef), read-only: a foreach, map or call that
# stores through its alias of it dies (eighth final audit, R3). A match
# or an s/// (not /r) pushes yes or no; `ref` of no reference pushes no.
my %READONLY = map { $_ => 1 } qw(
    defined not exists lt gt le ge eq ne slt sgt sle sge seq sne i_lt i_gt i_le i_ge i_eq i_ne xor isa
    wantarray ref match is_bool is_weak blessed eof
);


SoN::XS::overlay(__PACKAGE__);

1;
