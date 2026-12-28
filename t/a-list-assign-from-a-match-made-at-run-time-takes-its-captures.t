# ABOUTME: `my ($x, $y) = $s =~ /$re(.)(.)/`, its pattern made at run time, binds the captures, as a constant
# ABOUTME: pattern does: not the match's truth (a silent 1 for $x: found compiling T2 with itself).

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

use SoN::Deparse;

my $dir = tempdir(CLEANUP => 1);

sub run_perl ($src) {
    my $f = "$dir/r." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $out = qx(/usr/bin/timeout 10 $^X $f 2>/dev/null); unlink $f; return $out;
}

sub graph_of ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    unlink $f; return eval { Sereal::Decoder->new->decode($j) };
}

sub producer_stderr () {
    open my $fh, '<', "$dir/err" or return ''; local $/; return <$fh> =~ s/^\S+ syntax OK\n//mr;
}

sub round_trips ($src, $name) {
    my $want = run_perl($src);
    my $data = graph_of($src);
    my $err  = producer_stderr();
    is $err, '', "$name: the producer says nothing";
    if (!$data) { fail "$name: translates"; return }
    my $d = SoN::Deparse->new;
    my $out = $d->render($data);
    unless (defined $out) {
        my $g = $d->gap // '(no reason)'; $g =~ s/\n.*//s;
        fail "$name: renders"; diag $g; return;
    }
    my $got = run_perl($out);
    is $got, $want, $name
        or diag "--- emitted ---\n$out--- got ---\n$got--- want ---\n$want";
}


for my $case (
    [ 'one `my`',                'my ($x) = $s =~ /\Q$a\E(.)/; print "$x\n";' ],
    [ 'two',                     'my ($x, $y) = $s =~ /$a(.)(.)/; print "$x|$y\n";' ],
    [ 'two, one group',          'my ($x, $y) = $s =~ /$a(.)/; print $x, defined $y ? "y" : "n", "\n";' ],
    [ 'no match',                'my ($x) = $s =~ /$a$a(.)/; print defined $x ? "y" : "n", "\n";' ],
    [ 'no group',                'my ($x) = $s =~ /$a/; print "$x\n";' ],
    [ 'declared before',         'my ($x, $y) = (1, 2); ($x, $y) = $s =~ /$a(.)(.)/; print "$x|$y\n";' ],
    [ 'a package variable',      'our ($x) = $s =~ /$a(.)/; print "$x\n";' ],
    [ 'an element',              'my %h; ( $h{x}, $h{y} ) = $s =~ /$a(.)(.)/; print "$h{x}|$h{y}\n";' ],
    [ 'a value after it',        'my ($x, $y, $z) = ( $s =~ /$a(.)(.)/, 7 ); print "$x|$y|$z\n";' ],
    [ 'against a qr',            'my $r = $ARGV[0] ? qr/x/ : qr/b(.)(.)/; my ($x, $y) = $s =~ $r; print "$x|$y\n";' ],
    [ 'in a loop',               'for my $t ( $s, "xbyz" ) { my ($x, $y) = $t =~ /$a(.)(.)/; print "$x|$y\n" }' ],
) {
    my ( $name, $body ) = @$case;
    round_trips( qq{use v5.42; my \$a = \$ENV{NOPE} // "b"; my \$s = "abcabd"; $body\n}, $name );
    round_trips( qq{use v5.42; sub f (\$s, \$a) { $body return } f( "abcabd", "b" );\n}, "$name, in a sub" );
}

# A SUB THAT RETURNS SUCH A MATCH gives a list to a list (its call was stamped Boolean).
for my $pat ( 'b(.)(.)', '$a(.)(.)' ) {
    my $w = graph_of( qq{use v5.42; sub f (\$s, \$a) { return \$s =~ /$pat/ } my \@l = f( "abcd", "b" ); print "\@l\\n";\n} );
    my ($call) = grep { ( $_->{op} // '' ) eq 'Call' && ( $_->{fields}{name} // '' ) eq 'main::f' } $w->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    is $call->{stamp}->name, 'List', "a call of a sub returning /$pat/, in a list";
}

done_testing;
