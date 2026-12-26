# ABOUTME: print, printf, say, close and eof on a handle a variable holds: perl looks the handle up (rv2gv) before
# ABOUTME: the arguments run, and dies there of none -- on the wire a PostfixDeref of sigil `*`, where it stands.
use 5.42.0;
use Test::More;
use File::Temp qw(tempfile);
use Sereal::Decoder ();
use SoN::Wire ();

# nodes($sub, $src) -> the file, and the nodes of that sub's graph in the wire of $src.
sub nodes ($sub, $src) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh $src;
    close $fh;
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal $pl 2>/dev/null);
    return $pl unless length $wire;
    return ( $pl, SoN::Wire::by_name(Sereal::Decoder->new->decode($wire))->{methods}{$sub}{nodes}->@* );
}
sub glob_deref ($n) { $n->{op} eq 'PostfixDeref' && $n->{fields}{sigil} eq '*' }

my $call = sub ($name) { sub ($n) { $n->{op} eq 'Call' && $n->{fields}{name} eq $name } };
my $print = sub ($n) { $n->{op} eq 'Print' };
my %DO = (
    print  => [ 'print $h "x";',            $print ],
    say    => [ 'say $h "x";',              $print ],
    printf => [ 'printf $h "%s", "x";',     $call->('prtf') ],
    close  => [ 'close $h;',                $call->('close') ],
    eof    => [ 'my $e = eof $h; $n = $e;', $call->('eof') ],
);
for my $what ( sort keys %DO ) {
    my ( $code, $is ) = $DO{$what}->@*;
    my ( $pl, @n ) = nodes( 'main::f', "use v5.42; our \$n;\nsub f (\$h) {\n    $code\n    return 1;\n}\nf(undef);\n" );
    my ($op) = grep { $is->($_) } @n;
    my ($d)  = grep { glob_deref($_) } @n;
    ok $op && $d, "$what: on the wire, and its handle's lookup" or next;
    is $op->{inputs}[0], $d->{id}, "$what: the handle is what was looked up";
    is $d->{fields}{line}, 3, "$what: its line";
    is $d->{fields}{file}, $pl, "$what: its file";
    ok $d->{fields}{strict}, "$what: under strict refs";
    ok defined $d->{control_in}, "$what: looked up where it stands";
    is !!$d->{fields}{soft}, $what =~ /close|eof/, "$what: soft -- undef dies under strict refs only -- for a close and an eof";

    ( undef, @n ) = nodes( 'main::f', "use feature 'say'; our \$n; sub f { my \$h = shift; $code return 1 }\nf(undef);\n" );
    ($d) = grep { glob_deref($_) } @n;
    ok $d && !$d->{fields}{strict}, "$what: not under strict refs";

    for my $in ( [ eval => "my \$r = eval { $code 1 }; return \$r" ], [ try => "use experimental 'try'; try { $code } catch (\$e) { \$n = \$e } return 1" ] ) {
        ( undef, @n ) = nodes( 'main::f', "use v5.42; our \$n; sub f (\$h) { $in->[1] }\nf(undef);\n" );
        ($d) = grep { glob_deref($_) } @n;
        ok $d, "$what in a $in->[0]: on the wire" or next;
        my ($exc) = grep { $_->{op} eq 'Exc' && $_->{inputs}[0] == $d->{id} } @n;
        ok $exc && ( grep { $_->{op} eq 'Region' && $_->{fields}{catch} && grep { $_ == $exc->{id} } $_->{inputs}->@* } @n ),
            "$what in a $in->[0]: its way out goes to the catch";
    }
}

# BEFORE THE ARGUMENTS RUN: the call follows the lookup on the control chain.
{
    my ( undef, @n ) = nodes( 'main::f', 'use v5.42; sub g { print "g"; return "x" } sub f ($h) { print $h g(); return 1 } f(undef);' );
    my %by = map { ( $_->{id} => $_ ) } @n;
    my ($at) = grep { $call->('main::g')->($_) || $call->('g')->($_) } @n;
    ok $at, 'the argument is a call on the wire';
    $at = $by{ $at->{control_in} // -1 } while $at && !glob_deref($at);
    ok $at, 'the handle is looked up before the argument is called';
}

# A HANDLE THAT CANNOT BE NONE has no lookup: a name, and a `my $fh` an open made.
for my $src ( 'print STDERR "x"; print "y";', 'open my $h, "<", "x" or return; print $h "x"; close $h;' ) {
    my ( undef, @n ) = nodes( 'main::f', "use v5.42; sub f () { $src return 1 }\nf();\n" );
    ok @n && !( grep { glob_deref($_) } @n ), "no lookup: $src";
}

# A PARAMETER USED AS A HANDLE is not a string for that: what is printed is.
{
    my ( undef, @n ) = nodes( 'main::f', 'use v5.42; sub f ($h, $s) { print $h $s; return 1 } f(shift(@ARGV), "a");' );
    my %stamp = map { ( $_->{fields}{name} => $_->{stamp} ) } grep { $_->{op} eq 'Parameter' } @n;
    is $stamp{'$h'}, 'Unknown', 'the handle: no type from the print';
    is $stamp{'$s'}, 'Str', 'what it prints: a string';
}

# THE DEPARSER spells the handle, and perl looks it up.
{
    my ( $pl ) = nodes( 'main::f', my $src = 'use v5.42; sub f ($h) { my $r = eval { print $h "x"; 1 }; print $r ? "ok\n" : "died $@"; return 1 } f(undef); f(\*STDOUT);' );
    require SoN::Deparse;
    my ( $fh, $f ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh $src; close $fh;
    my $out = eval { SoN::Deparse->new->render( SoN::Wire::by_name(Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null) )) ) };
    ok defined $out, 'deparses' or diag $@;
    open my $o, '>', "$f.out" or die; print $o $out // ''; close $o;
    is( ( qx($^X $f.out) =~ s/ at .*//r ), ( qx($^X $f) =~ s/ at .*//r ), '...to a program that prints the same' );
    unlink "$f.out";
}
done_testing;
