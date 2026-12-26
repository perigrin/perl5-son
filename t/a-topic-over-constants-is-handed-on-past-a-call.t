# ABOUTME: `map { ($_ => $o->m) } 0, 1`: $_ is a constant, which nothing can store into, so handing it on past a call
# ABOUTME: that might store $_ is no refusal. Over a variable it still is (or prints what perl prints).
use 5.42.0;
use Test::More;
use File::Temp qw(tempfile);
use Sereal::Decoder ();
use SoN::MOP::Type ();
use SoN::Deparse;

sub run ($src) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh "use v5.42; no warnings; $src\n";
    close $fh;
    my $wire = qx($^X -Mblib -MO=-q,SoN,sereal,not_package=SoN $pl 2>/dev/null);
    my $perl = do { local $ENV{SON_PP} = 1; qx($^X -Mblib -MO=-q,SoN,sereal,not_package=SoN $pl 2>/dev/null) };
    ok $perl eq $wire, "the C and the Perl agree: $src";
    my $text = eval { SoN::Deparse->new->render( Sereal::Decoder->new->decode($wire) ) } // return ( undef, scalar qx($^X $pl) );
    my ( $oh, $out ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $oh $text;
    close $oh;
    return ( scalar qx(timeout 10 $^X $out 2>&1), scalar qx($^X $pl) );
}
my $w = 'package O { sub w { my ($s, $c) = @_; $c->(); return 3 } } my $o = bless {}, "O"; my $c = sub { eval { $_ = 9 }; 1 };';
for my $src (
    "$w my %h = map { ( \$_ => \$o->w(\$c) ) } 0, 1; print join(',', map { \"\$_\$h{\$_}\" } sort keys %h), \"\\n\";",
) { my ( $got, $want ) = run($src); is $got, $want, $src }
for my $src (
    "$w my \@v = (0, 1); my \@l = map { ( \$_ => \$o->w(\$c) ) } \@v; print \"\@l\\n\";",
    "$w my \$v = 4; my \@l = map { ( \$_ => \$o->w(\$c) ) } 1, \$v; print \"\@l\\n\";",
    "$w my \@l = map { ( \$_ => \$o->w(\$c) ) } 1 .. 2; print \"\@l\\n\";",
    "$w my \@l = map { local \$_ = 5; ( \$_ => \$o->w(\$c) ) } 1, 2; print \"\@l\\n\";",
    "$w my \@l; for (1 .. 2) { push \@l, \$_, \$o->w(\$c) } print \"\@l\\n\";",
    "$w for (1 .. 2) { my \@l = (\$_, \$o->w(\$c)); print \"\@l\\n\" }",
    "$w my \@l; for (4, 5) { push \@l, \$_, \$o->w(\$c) } print \"\@l\\n\";",
    "$w my \$v = 7; my \@l = map { my \@m; for (\$v) { \@m = (\$_, \$o->w(\$c)) } \"\@m\" } 1, 2; print \"\@l\\n\";",
    "$w my \$v = 4; my \@l; for (\$v) { push \@l, ( map { \$_ } \$_, 1 ), \$o->w(\$c) } print \"\@l\\n\";",
) { my ( $got, $want ) = run($src); ok !defined $got || $got eq $want, "refused, or as perl: $src" or diag "$got / $want" }
done_testing;
