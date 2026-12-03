# frozen_string_literal: true

require "psych"

def field(mapping, name)
  return unless mapping.is_a?(Psych::Nodes::Mapping) && [nil, "tag:yaml.org,2002:map"].include?(mapping.tag)

  pairs = mapping.children.each_slice(2)
  return if pairs.any? { |key, _| key.respond_to?(:value) && key.value == "<<" }

  matches = pairs.select { |key, _| key.is_a?(Psych::Nodes::Scalar) && key.value == name }
  matches.first.last if matches.length == 1
end

file, repository, image_key, expected = ARGV
begin
  documents = Psych.parse_stream(File.read(file)).children
  exit 1 unless documents.length == 1

  image = field(documents.first.root, "image")
  repo_value = field(image, "repository")
  image_value = field(image, image_key)
  exit 1 unless repo_value.is_a?(Psych::Nodes::Scalar) && repo_value.value == repository
  exit 1 unless image_value.is_a?(Psych::Nodes::Scalar)
  exit 1 unless [repo_value, image_value].all? { |value| [nil, "tag:yaml.org,2002:str"].include?(value.tag) }
  if image_key == "digest"
    exit 1 if image.children.each_slice(2).any? { |key, _| key.is_a?(Psych::Nodes::Scalar) && key.value == "tag" }
    exit 1 unless image_value.value.match?(/\Asha256:[0-9a-f]{64}\z/)
  end
  exit 1 if expected && image_value.value != expected
rescue Psych::Exception, IOError, SystemCallError
  exit 1
end
