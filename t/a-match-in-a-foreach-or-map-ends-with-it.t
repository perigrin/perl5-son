# ABOUTME: perl scopes $1 to the block: after a foreach, a map or a grep it is the match's from before the loop.
# ABOUTME: The walk left the body's match standing, and the capture read it.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();
use SoN::Wire ();

my $dir = tempdir( CLEANUP => 1 );

# patterns($src): the pattern of the match that each capture of the program reads, in order.
sub patterns ($src) {
    my $file = "$dir/m.pl";
    open my $fh, '>', $file or die "open $file: $!";
    print {$fh} "no warnings; my \$s = 'abc'; \$s =~ /(a)/; $src\n";
    close $fh or die "close $file: $!";
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal $file 2>$dir/err);
    return 'no wire' if !length $wire;
    my $nodes = Sereal::Decoder->new->decode($wire)->{methods}{'main::__PROGRAM__'}{nodes};
    my %by    = map { $_->{id} => $_ } @$nodes;
    return join ' ', sort map { $by{ $_->{inputs}[0] }{fields}{pattern} // $by{ $_->{inputs}[0] }{op} } grep { $_->{op} eq 'RegexCapture' } @$nodes;
}

is( patterns('for my $i (1) { $s =~ /(b)/ } print $1;'),                    '(a)',     'a foreach' );
is( patterns('for my $i (1 .. 3) { $s =~ /(b)/ } print $1;'),               '(a)',     '... over a range' );
is( patterns('$s =~ /(b)/ for 1; print $1;'),                               '(a)',     '... as a modifier' );
is( patterns('for my $i (1) { $s =~ /(b)/; print $1 } print $1;'),          '(a) (b)', 'the body reads its own' );
is( patterns('my @l = map { $s =~ /(b)/; 0 } 1; print $1;'),                '(a)',     'a map' );
is( patterns('my ($l) = grep { $s =~ /(b)/ } 1; print $1;'),                '(a)',     'a grep' );
is( patterns('my @l = ( $1, ( map { $s =~ /(b)/; 0 } 1 ), $1 ); print @l;'), '(a)',    'after it in the same list' );
is( patterns('if ($s) { for (1) { $s =~ /(b)/ } print $1 }'),               '(a)',     'in an arm' );
is( patterns('my $k = 0; while ( $k++ < 2 ) { $s =~ /(c)/; for (1) { $s =~ /(b)/ } print $1 }'), '(c)', 'in a loop' );

done_testing;
