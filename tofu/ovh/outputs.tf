output "injectors" {
  description = "Nom, rôle et adresse de chaque injecteur (aussi écrit dans inventory.json)."
  value = {
    for name, vm in openstack_compute_instance_v2.injector : name => {
      role  = local.injectors[name].role
      vm_id = vm.id
      ipv4  = vm.access_ip_v4
    }
  }
}

output "inventory_file" {
  value = local_file.inventory.filename
}
