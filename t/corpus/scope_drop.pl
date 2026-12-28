# A value whose going a program can see: the wire says where its scope ends.
use strict;
use warnings;
package Noisy;
sub new { my ($class, $n) = @_; return bless { n => $n }, $class }
sub DESTROY { my ($self) = @_; print "gone $self->{n}\n"; return }
package main;
{
    my $x = Noisy->new(1);
    print "in\n";
}
print "out\n";
