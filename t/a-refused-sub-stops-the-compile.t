# ABOUTME: A sub B::SoN cannot translate stops the compile: no wire, a failing exit, and every refusal named on
# ABOUTME: stderr -- the program's, a followed module's (called or not), and what runs before the main line.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );
sub spew ( $f, $s ) { open my $fh, '>', "$dir/$f" or die $!; print $fh $s; close $fh; return "$dir/$f" }

# compile($src) -> ( the wire, the exit status, stderr )
sub compile ( $src, $format = 'json' ) {
    my $f    = spew( 'g.pl', $src );
    my $wire = qx($^X -I$dir -Ilib -MO=-q,SoN,$format,not_package=SoN $f 2>$dir/err);
    my $exit = $?;
    return ( $wire, $exit, do { local ( @ARGV, $/ ) = "$dir/err"; <> } );
}
my $EVAL = q{{ my $x = 7; my $y = eval q{$x}; $y }};

for my $format (qw(json sereal)) {
    my ( $wire, $exit, $err ) = compile( "package C; sub get $EVAL sub put $EVAL package main; print C->get, qq{\\n};", $format );
    is $wire, '', "$format: no wire";
    isnt $exit, 0, "$format: a failing exit";
    like $err, qr/C::get: GAP: a string eval of code known here, inside a sub/, "$format: the refusal, by name";
    like $err, qr/C::put: GAP: /, "$format: and every other, called or not";
}

spew( 'Mod.pm', "package Mod; use v5.42; sub used { return 1 } sub never $EVAL 1;" );
my ( $wire, $exit, $err ) = compile("use Mod; print Mod::used(), qq{\\n};");
is $wire, '', 'a followed module\'s sub nothing calls: no wire';
isnt $exit, 0, 'a failing exit';
like $err, qr/Mod::never: GAP: /, 'named';

( $wire, $exit, $err ) = compile(q{sub f { return 2 } print f(), "\n";});
is $exit, 0, 'nothing refused: a wire';
like $wire, qr/"methods"/, 'written';
unlike $wire, qr/"(?:refused|start_up)"/, 'which has no place for a refusal';

done_testing;
