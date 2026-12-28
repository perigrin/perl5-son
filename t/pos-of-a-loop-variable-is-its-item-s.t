# ABOUTME: pos($x), and an m//g on $x, name the item a foreach's $x is, where the
# ABOUTME: body reaches it by reference: not a variable $x of their own, nor a copy.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use SoN::Deparse;
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

for my $test (
    [ 'pos set, then \G'   => 'pos($x) = 1; $x =~ /\G(.)/gc; print $1, pos($x), ";"' ],
    [ 'm//g goes on'       => 'pos($x) = 0; while ( $x =~ /([a-z])/g ) { print $1, pos($x), ";" }' ],
    [ 'a \G without /g'    => 'pos($x) = 1; print $x =~ /\Gb/ ? "y" : "n"' ],
) {
    my ( $what, $body ) = @$test;
    my $f = "$dir/g.pl";
    open my $fh, '>', $f or die $!; print $fh "use v5.42;\nmy \@p;\nfor my \$x ( split /;/, 'ab;cd' ) { $body; push \@p, \$x }\nprint \"\@p\";\n"; close $fh;
    my $want = qx($^X $f);
    my $w = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err) );
    ok !( grep { $_->{op} eq 'LexicalAccess' && $_->{fields}{symbol} eq 'x' } $w->{methods}{'main::__PROGRAM__'}{nodes}->@* ), "$what: no variable \$x";
    open $fh, '>', "$dir/d.pl" or die $!; print $fh SoN::Deparse->new->render($w); close $fh;
    is scalar qx(timeout 5 $^X $dir/d.pl 2>&1), $want, "$what: rendered, it prints what perl does";
}

done_testing;
