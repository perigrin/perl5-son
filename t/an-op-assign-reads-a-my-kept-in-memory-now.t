# ABOUTME: `$p *= 2` and `$p++` of a `my` kept in memory (a sub captures it, a reference is to it)
# ABOUTME: read it where they run: not the value a list assignment bound before a call stored it.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

my $dir = tempdir( CLEANUP => 1 );
sub run_perl ($src) {
    open my $fh, '>', "$dir/r.pl" or die $!; print $fh $src; close $fh;
    return scalar qx(timeout 10 $^X $dir/r.pl 2>/dev/null);
}
for my $body (
    ( map { "g(); \$p $_ 2;" } qw(+= -= *= /= %= **= <<= >>= &= |= ^= x= .= //= ||= &&=) ),
    'g(); $p++;', 'g(); $p--;', 'g(); print $p++, ++$p;',
    '$p += g();', '$p .= g();',
    'for (1, 2) { g(); $p *= 2; print $p }',
    'my $r = \$p; $$r = 7; $p += 1; print $p; $$r = 9; $p **= 2;',
) {
    my $want = run_perl( "my (\$p) = (5); sub g { \$p += 1; 3 }\n$body\nprint \"|\$p\\n\";\n" );
    my $j    = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $dir/r.pl 2>$dir/err);
    my $d    = SoN::Deparse->new;
    my $out  = $j ? $d->render( Sereal::Decoder->new->decode($j) ) : undef;
    is defined $out ? run_perl($out) : 'GAP: ' . ( $d->gap // '' ), $want, $body or diag $out // '';
}
done_testing;
