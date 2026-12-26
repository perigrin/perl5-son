# ABOUTME: a call to an XS sub carries xs on the wire: it has no Perl source, so a
# ABOUTME: backend refuses it by name. A pure-Perl sub from another module does not.
use 5.42.0;
use Test::More;
use File::Temp qw(tempfile tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();

my $dir = tempdir( CLEANUP => 1 );
{ open my $o, '>', "$dir/PurePerl.pm" or die $!; print $o "package PurePerl;\nsub wrap { return \"<\$_[0]>\" }\n1;\n"; close $o }

sub calls ($src) {
    my ($fh, $pl) = tempfile(SUFFIX => '.pl', UNLINK => 1);
    print $fh $src; close $fh;
    my $json = qx($^X -Ilib -I$dir -MO=-q,SoN,sereal $pl 2>/dev/null);
    my %by;
    my $walk; $walk = sub ($x) {
        if (ref $x eq 'HASH') { $by{ $x->{fields}{name} } = $x->{fields} if ( $x->{op} // '' ) eq 'Call' && defined $x->{fields}{name}; $walk->($_) for values %$x }
        elsif (ref $x eq 'ARRAY') { $walk->($_) for @$x }
    };
    $walk->(Sereal::Decoder->new->decode($json));
    return \%by;
}

my $c = calls(qq{use mro;\nmy \$i = \$ENV{X} // 'main';\nprint mro::get_linear_isa(\$i)->[0], "\\n";\n});
ok($c->{'mro::get_linear_isa'}, 'the XS call is there');
ok($c->{'mro::get_linear_isa'}{xs}, 'and says it is XS');

# (`f($h{k} // 1)` hands the element on: refused where the callee may store it)
$c = calls(qq{use PurePerl;\nmy \$t = \$ENV{X} // 'a b';\nprint PurePerl::wrap(\$t), "\\n";\n});
# A PURE-PERL MODULE IS FOLLOWED: its sub is on the wire
# (wire-a-used-module-s-subs-are-included.t).
ok($c->{'PurePerl::wrap'}, 'the pure-Perl call is there');
ok(!$c->{'PurePerl::wrap'}{xs}, 'and is not XS');
done_testing;
