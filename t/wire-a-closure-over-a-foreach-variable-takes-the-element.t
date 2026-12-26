# ABOUTME: A foreach's variable a closure captures is the array's element: its MakeCell is over that element's place,
# ABOUTME: made where the pass begins, and one no closure captures has none.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();

my $dir = tempdir( CLEANUP => 1 );

# the nodes of main::f, by id
sub f_of ($src) {
    open my $fh, '>', "$dir/p.pl" or die $!;
    print {$fh} "use 5.42.0;\nno warnings;\n$src\n";
    close $fh;
    my $out = qx{$^X -Ilib -MO=-q,SoN,sereal $dir/p.pl 2>$dir/err};
    my $w = length $out ? Sereal::Decoder->new->decode($out) : return {};
    return { map { $_->{id} => $_ } $w->{methods}{'main::f'}{nodes}->@* };
}

for my $case (
    [ 'read',    'sub { $t }',            0 ],
    [ 'written', 'sub ($v) { $t += $v }', 1 ],
) {
    my ( $name, $closure, $written ) = @$case;
    my $n = f_of("sub f (\$r) { my \@t = \@\$r; my \@p; for my \$t (\@t) { push \@p, $closure } return \\\@p } f([1, 2]);");
    my ($cell) = grep { $_->{op} eq 'MakeCell' && ( $n->{ $_->{inputs}[0] // -1 } // {} )->{op} eq 'Subscript' } values %$n;
    ok $cell, "$name in the closure: a cell over an element" or next;
    ok $n->{ $cell->{inputs}[0] }{fields}{place}, "$name: the element's place, not its value";
    is !!$cell->{fields}{captured_written}, !!$written, "$name: captured_written says so";
}

my $n = f_of('sub f ($r) { my @t = @$r; my $s = 0; for my $t (@t) { $s += $t } return $s } f([1, 2]);');
ok scalar(%$n), 'no closure: it builds';
ok !( grep { $_->{op} eq 'MakeCell' } values %$n ), 'and makes no cell';

done_testing;
