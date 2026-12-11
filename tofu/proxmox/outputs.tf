output "injectors" {
  description = "Nom, rôle, adresse et nœud de chaque injecteur (aussi écrit dans inventory.json)."
  value = {
    for name, vm in proxmox_virtual_environment_vm.injector : name => {
      role  = local.injectors[name].role
      vm_id = vm.vm_id
      ipv4  = split("/", local.injectors[name].ipv4)[0]
      node  = local.injectors[name].node
    }
  }
}

output "inventory_file" {
  value = local_file.inventory.filename
}
