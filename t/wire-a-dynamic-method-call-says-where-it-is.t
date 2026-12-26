# ABOUTME: `$o->$name()` says where it is, as every other call to a sub does: `caller` in the
# ABOUTME: callee answers its file and line, so the wire's Call carries them.
use 5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub wire ($src) {
    my $f = "$dir/p.pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$dir/err);
    return eval { Sereal::Decoder->new->decode($j) };
}
sub calls ($w, $kind) {
    my @c;
    my $walk; $walk = sub ($x) {
        if (ref $x eq 'HASH') {
            push @c, $x->{fields} if ( $x->{op} // '' ) eq 'Call' && ( $x->{fields}{dispatch_kind} // '' ) eq $kind;
            $walk->($_) for values %$x;
        }
        elsif (ref $x eq 'ARRAY') { $walk->($_) for @$x }
    };
    $walk->($w->{methods}{'main::__PROGRAM__'} // {});
    return @c;
}

my $w = wire(<<'PERL');
package Bar;
sub hi { return (caller(0))[2] }
package main;
my $b = bless {}, "Bar";
my $name = "hi";
print $b->$name, "\n";
PERL
ok $w, 'the wire decodes';
my @c = calls($w, 'dynamic_method');
is scalar(@c), 1, 'one dynamic method call';
is $c[0]{line}, 6, 'it carries its line';
ok defined $c[0]{file}, 'and its file';

done_testing;
