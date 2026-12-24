# ABOUTME: `if (A && (my $x = B)) { ... $x ... }` and `my $x = B or next;` in an arm are built: a write
# ABOUTME: that runs only after the `my` ran leaves no older value where it did not.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp ();

my $dir = File::Temp->newdir;
my sub said ($text) {
    open my $h, '>', "$dir/p.pl" or die $!;
    print $h "use v5.36;\n$text\n";
    close $h;
    my $out = qx($^X -Ilib -MO=-q,SoN,sereal $dir/p.pl 2>&1 >/dev/null);
    return $out =~ /(GAP:[^\n]*)/ ? $1 : '';
}
my $gap = qr/GAP: a `my` under a condition, skipped, keeps the value its pad held/;

my sub loop ($body) { "sub f (\$c, \@l) { my \$n = 0; for my \$i (\@l) { $body } \$n } f( 1, {} );" }

for my $body (
    # (chalk's Analysis::_replay_classes, _iv_transfer, Graph::program_nodes)
    'if ( $c && ( my $x = $i->{k} ) ) { $n .= $_ for $x->@* }',
    'if ( $c && ( my $x = $i->{k} ) ) { $x = $x->{j} if ref $x; $n .= $x }',
    'if ( $c > 1 && $c < 9 && ( my $x = $i->{k} ) ) { $x = $x->{j} if ref $x; $n = $x } else { $n = 3 }',
    'if ( $c && ( my $x = $i->{k} ) && ( $n = 4 ) ) { $x = $x->{j} if ref $x; $n .= $x }',
    # (Analysis::_attach_autoload: what a branch tests always runs)
    'if ($c) { my $x = $i->{k} or next; $x = $x->{j} if ref $x; $n .= $x }',
    'if ($c) { my $x = $i->{k} or next; $n .= $_ for $x->@* }',
) {
    is said( loop($body) ), '', $body;
}

# (a write that may run where the `my` did not: perl's pad keeps the value)
for my $body (
    'if ( $c && ( my $x = $i->{k} ) ) { $n .= $_ for $x->@* } else { $x = $x->{j} if ref $x; $n .= $x }',
    'if ( $c || ( my $x = $i->{k} ) ) { $x = $x->{j} if ref $x; $n .= $x }',
    'my $x = $i->{k} if $c; $x = $x->{j} if ref $x; $n .= $x;',
) {
    like said( loop($body) ), $gap, "refused: $body";
}

done_testing;
