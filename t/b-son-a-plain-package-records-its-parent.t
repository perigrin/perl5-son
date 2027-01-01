# ABOUTME: A plain package that inherits -- `use parent` at compile time, or a
# ABOUTME: constant `our @ISA = ("Base")` on the main line -- has a class record; `parents` is its @ISA.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp ();

my $dir = File::Temp->newdir;
{ open my $o, '>', "$dir/ParOther.pm" or die $!; print $o "package ParOther;\nsub hi { 'p' }\n1;\n"; close $o }

sub son_json ($source) {
    my ($fh, $tmp) = File::Temp::tempfile(SUFFIX => '.pl', UNLINK => 1);
    print $fh $source;
    close $fh;
    return Sereal::Decoder->new->decode(scalar `$^X -Ilib -I$dir -MO=-q,SoN,sereal $tmp 2>/dev/null`);
}

# pvm 056: Derived has no subs of its own, so it had no record at all, and
# a plain package's parent was never recorded.
for my $case (
    [ q{package Base; sub hi { "base" }
        package Derived; our @ISA = ("Base");
        package main; my $o = bless {}, "Derived"; print $o->SUPER::hi(), "\n";}, 'a constant @ISA on the main line' ],
    [ q{package Base; sub hi { "base" }
        package Derived; use parent -norequire, "Base";
        package main; my $o = bless {}, "Derived"; print $o->hi(), "\n";}, 'use parent' ],
) {
    my ($src, $name) = @$case;
    my $d = son_json($src);
    ok(exists $d->{classes}{Derived}, "$name: Derived has a class record");
    is($d->{classes}{Derived}{parents}, ['Base'], "$name: its parent is Base");
}

# A parent nothing calls a method on directly is recorded too (Mid).
{
    my $d = son_json(q{package Base; sub hi { "b" } package Mid; our @ISA = ("Base"); package Leaf; our @ISA = ("Mid");
        package main; my $o = bless {}, "Leaf"; print $o->hi(), "\n";});
    is($d->{classes}{Leaf}{parents}, ['Mid'], 'two levels: Leaf inherits from Mid');
    is(($d->{classes}{Mid} // {})->{parents}, ['Base'], 'two levels: Mid has a record, inheriting from Base');
}

# Set at run time after a method call, or under a branch: perl's answer
# depends on when, so no parent is claimed.
for my $case (
    [ q{package Base; sub hi { "b" } package main; my $o = bless {}, "Derived"; print $o->hi;
        @Derived::ISA = ("Base"); print $o->hi, "\n";}, 'after a method call' ],
    [ q{package Base; sub hi { "b" } package main; if (@ARGV) { @Derived::ISA = ("Base") }
        my $o = bless {}, "Derived"; print $o->hi, "\n";}, 'under a branch' ],
) {
    my ($src, $name) = @$case;
    my $d = son_json($src);
    ok(exists $d->{classes}{Base}, "$name: the program was translated");
    ok(!defined(($d->{classes}{Derived} // {})->{parents}), "$name: no parent claimed");
}

# A parent from another file is named as any other is.
{
    my $d = son_json(q{package B2; use ParOther; our @ISA = ('ParOther'); sub new { bless {}, shift } sub m { "m" }
        package main; print B2->new->m, "\n";});
    ok(exists $d->{classes}{B2}, 'another file\'s parent: the program was translated');
    is($d->{classes}{B2}{parents}, ['ParOther'], 'another file\'s parent: named');
}

# More than one: each, in the order of @ISA.
{
    my $d = son_json(q{package Base; sub hi { "b" } package Other; sub hi { "o" }
        package Derived; our @ISA = ("Base", "Other");
        package main; my $o = bless {}, "Derived"; print $o->hi(), "\n";});
    is($d->{classes}{Derived}{parents}, [ 'Base', 'Other' ], 'two parents: both, in order');
    is($d->{classes}{Base}{parents}, [], 'no @ISA at all: no parents');
    ok(!grep({ exists $_->{parent} } values $d->{classes}->%*), 'no record has the old single parent');
}

# What the program does after it does not matter.
{
    my $d = son_json(q{package Base; sub hi { "b" } package Derived; our @ISA = ("Base");
        package main; if (@ARGV) { print "x" } for my $i (1, 2) { print $i } print Derived->hi, "\n";});
    is($d->{classes}{Derived}{parents}, ['Base'], 'an if and a loop after it: its parent is Base');
}

# What may write @ISA at another time leaves the list unknown, and a read does not.
for my $case (
    [ q{sub late { push @F::ISA, 'A' } late();},                    undef, 'a push in a sub' ],
    [ q{sub named ($c) { push @{"${c}::ISA"}, 'A' } named('F');},   undef, 'an array named by a string' ],
    [ q{my $r = \@F::ISA; push $r->@*, 'A';},                       undef, 'a reference to it' ],
    [ q{$F::ISA[0] = 'A';},                                         undef, 'an element' ],
    [ q{$_ = 'A' for $F::ISA[0];},                                  undef, 'an alias of an element' ],
    [ q{print scalar(@F::ISA), $F::ISA[0] // '';},                  [],    'a read' ],
) {
    my ($src, $want, $name) = @$case;
    my $d = son_json(qq{use v5.42; no strict 'refs'; package A { sub a {1} } package F { sub new { return bless {}, shift } }
        package main; $src print F->new isa A ? 1 : 0;});
    ok(exists $d->{classes}{F}, "$name: the program was translated");
    is($d->{classes}{F}{parents}, $want, "$name: " . ($want ? 'known' : 'not known'));
}
{
    my $d = son_json(q{package A { sub a {1} } package B2 { sub b {1} } package F { use parent -norequire, 'A'; sub f {1} }
        push @F::ISA, 'B2'; print F->b;});
    ok(exists $d->{classes}{F}, 'a push after use parent: the program was translated');
    is($d->{classes}{F}{parents}, undef, 'a push after use parent: not known');
}

# A parent with no subs, of a class that no call names: what looks a method up goes through it.
{
    my $d = son_json(q{package Top { sub new { bless {}, shift } sub m {1} } package Left { use parent -norequire, 'Top' }
        package Bare { } package Both { use parent -norequire, 'Left', 'Bare'; sub b {1} }
        package Under { use parent -norequire, 'Both' } package main; print Under->new->m;});
    is( { map { $_ => $d->{classes}{$_}{parents} } qw(Under Both Left Bare Top) },
        { Under => ['Both'], Both => [ 'Left', 'Bare' ], Left => ['Top'], Bare => [], Top => [] }, 'each class above has a record' );
}

done_testing;
