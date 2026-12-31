# ABOUTME: `if (A && (my $x = B)) { ... $x ... }` and `my $x = B or next;` in an arm are built: a write
# ABOUTME: that runs only after the `my` ran leaves no older value where it did not. Any other stays for the next call.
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
    # (Builder::Regex's: a reference and a closure, where the `my` ran)
    'if ( $c && defined( my $x = $i->{k} ) ) { my $r = \\$x; my $f = sub { $x++ }; $f->(); $n .= $$r }',
) {
    is said( loop($body) ), '', $body;
}

# (a write that may run where the `my` did not: the next call reads it, so the
# variable is one location for every call, emptied where the `my` ran)
for my $body (
    'if ( $c && ( my $x = $i->{k} ) ) { $n .= $_ for $x->@* } else { $x = $x->{j} if ref $x; $n .= $x }',
    'if ( $c || ( my $x = $i->{k} ) ) { $x = $x->{j} if ref $x; $n .= $x }',
    'my $x = $i->{k} if $c; $x = $x->{j} if ref $x; $n .= $x;',
    'my $x = 1 if $c; $n .= $x; $x = [];',
) {
    is said( loop($body) ), '', $body;
}

# (refused: a reference or a closure may hold it, each depth of a recursion has its
# own, a closure's sub is made anew, and an array is not kept yet)
for my $sub (
    'sub f ($c) { my $x = 1 if $c; return \$x } f(0);',
    'sub f ($c) { my $x = 1 if $c; return sub { $x++ } } f(0);',
    'sub f ($c) { my $x = 1 if $c; $x .= "x"; return sub { $x++ } } f(0);',
    'sub f ($c) { my $x = 1 if $c; $x .= "x"; f( $c - 1 ) if $c; return $x } f(0);',
    'my $f = sub ($c) { my $x = 1 if $c; $x .= "x"; return $x }; $f->(0);',
    'sub f ($c) { my @x = (1) if $c; push @x, 2; return scalar @x } f(0);',
    'sub f ($c) { my %x = ( 1, 2 ) if $c; $x{k}++; return scalar keys %x } f(0);',
) {
    like said($sub), $gap, "refused: $sub";
}

done_testing;
