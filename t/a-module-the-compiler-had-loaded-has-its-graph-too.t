# ABOUTME: A module the compiler had loaded before the program (here by -M) is a graph of its own statements as any
# ABOUTME: other is, standing before the first `use` that reaches it -- through a module that uses it, too.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp ();

my $dir = File::Temp->newdir;
my sub put ($name, $src) { open my $h, '>', "$dir/$name" or die $!; print $h $src; close $h }
put('UeEarly.pm', "package UeEarly; our \$n = 2; sub n { \$n } 1;\n");
put('UeMod.pm', "package UeMod; use v5.42; use UeEarly; sub tw (\$x) { \$x * UeEarly::n() } 1;\n");
put('UePlain.pm', "package UePlain; our \$v = 1; 1;\n");
# each BEGIN block in order: a `use` by the file it requires, a file's statements by the package they run in
my sub blocks ($src) {
    put('p.pl', $src);
    my $w = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -I$dir -MUeEarly -MO=-q,SoN,sereal,not_package=SoN $dir/p.pl 2>$dir/err) );
    return [ map {
        my @n = $_->{nodes}->@*;
        my ($mark) = grep { $_->{op} eq 'PackageMark' } @n;
        my %by = map { ( $_->{id} => $_ ) } @n;
        my ($req) = grep { $_->{op} eq 'Call' && $_->{fields}{name} eq 'require' } @n;
        $mark ? "file $mark->{fields}{package}" : $req ? 'use ' . $by{ $req->{inputs}[0] }{fields}{value} : 'other';
    } grep { $_->{phase} eq 'BEGIN' } $w->{phase_blocks}->@* ];
}
is blocks("use UePlain; use UeMod; print UeMod::tw(21);\n"),
    [ 'file UePlain', 'use UePlain.pm', 'file UeEarly', 'file UeMod', 'use UeMod.pm' ], 'through the module that uses it';
is blocks("use UeEarly (); use UeMod; print UeMod::tw(21);\n"),
    [ 'file UeEarly', 'use UeEarly.pm', 'file UeMod', 'use UeMod.pm' ], "at the program's own use, where that comes first";
done_testing;
