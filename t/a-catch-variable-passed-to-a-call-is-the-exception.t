# ABOUTME: A catch block's variable, passed to a call (or referred to, or captured), is the exception:
# ABOUTME: not a `my` slot nothing stores (it read as undef, silently: found testing T2 on its own dies).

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


my $subs = 'sub f { die "ab$_[0]" } sub r ($e) { print length($e), "[$e]" } sub w { $_[0] = "Q"; return 0 } sub k { my $c = shift; $c->() } ';
for my $case (
    [ 'handed to a sub',            'try { f("t\n") } catch ($e) { r($e) } print "end\n";' ],
    [ 'to one that stores it',      'try { f("t\n") } catch ($e) { w($e); print "$e\n" }' ],
    [ 'read before and after',      'try { f("t\n") } catch ($e) { print $e; r($e); print $e }' ],
    [ 'changed, then handed on',    'try { f("t\n") } catch ($e) { $e .= "x"; r($e) }' ],
    [ 'by a reference',             'try { f("t\n") } catch ($e) { my $p = \$e; print $$p; $$p = 3; print "$e\n" }' ],
    [ 'captured by a closure',      'try { f("t\n") } catch ($e) { k( sub { print $e; $e = 4 } ); print "$e\n" }' ],
    [ 'one after another',          'try { f("t\n") } catch ($e) { r($e) } try { f("uu\n") } catch ($e) { r($e) }' ],
    [ 'one inside another',         'try { f("t\n") } catch ($e) { try { f("uu\n") } catch ($e) { r($e) } r($e) }' ],
    [ 'in a loop',                  'for my $i ( 1 .. 3 ) { try { f("$i\n") if $i != 2 } catch ($e) { r($e); next } print "ok$i\n" }' ],
    [ 'in an arm',                  'if (@ARGV == 0) { try { f("t\n") } catch ($e) { r($e) } }' ],
) {
    my ( $name, $body ) = @$case;
    round_trips( "use v5.42; no warnings; $subs$body\n", $name );
    round_trips( "use v5.42; no warnings; $subs sub g { $body return 1 } print g(), qq{\\n};\n", "$name, in a sub" );
}

done_testing;
