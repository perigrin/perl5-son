# ABOUTME: A followed module's file is code in T1: a BEGIN graph just before the `use` that loaded it,
# ABOUTME: naming the lexicals its subs share, so a sub reading a file's closure, qr or object is built.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp ();

# THE DEFECT: perl freed the file's ops, so its state was read back as values
# at CHECK; `my $f = sub {...}`, `my $re = qr/b/` and an object are no literal,
# and every sub that read one was dropped (27 of chalk's own).
my $dir = File::Temp->newdir;
sub file ($name, $src) { open my $h, '>', "$dir/$name" or die $!; print $h $src; close $h }
file('UgB.pm', "package UgB; use v5.42; our \$N = 3; my \$re = qr/b/; sub hit (\$s) { \$s =~ \$re } 1;\n");
file('UgA.pm', "package UgA; use v5.42; use UgB; my \$f = sub (\$n) { \$n + \$UgB::N }; sub add (\$n) { \$f->(\$n) } 1;\n");
file('u.pl', "use v5.42; use UgA; use UgB; print UgA::add(4), UgB::hit('abc') ? 'y' : 'n', qq{\\n};\n");

my $json = qx($^X -Ilib -I$dir -MO=-q,SoN,sereal,not_package=SoN $dir/u.pl 2>$dir/err);
my $err  = do { open my $h, '<', "$dir/err" or die $!; local $/; <$h> // '' };
unlike $err, qr/skipped/, 'no sub is dropped' or diag $err;
my $w = Sereal::Decoder->new->decode($json);
ok $w->{methods}{$_}, "$_ is built" for qw(UgA::add UgB::hit);
is $w->{start_up}, undef, 'nothing refuses the program';

# (a file's graph stores its file lexicals; a use's requires a file)
my @order = map {
    my $p = $_;
    my %by = map { $_->{id} => $_ } $p->{nodes}->@*;
    my ($file) = map { $_->{fields}{file} } grep { $_->{op} eq 'LexicalAccess' && $_->{fields}{file} } $p->{nodes}->@*;
    my ($req)  = map { $by{ $_->{inputs}[0] }{fields}{value} } grep { $_->{op} eq 'Call' && ( $_->{fields}{name} // '' ) eq 'require' } $p->{nodes}->@*;
    $file ? 'file ' . $file =~ s{.*/}{}r : ( $req // '' ) =~ /\.pm\z/ ? "use $req" : ();
} grep { $_->{phase} eq 'BEGIN' } $w->{phase_blocks}->@*;
is \@order, [ 'file UgB.pm', 'file UgA.pm', 'use UgA.pm', 'use UgB.pm' ],
    'each file once, before the use that loaded it; a file it uses, before it';
done_testing;
