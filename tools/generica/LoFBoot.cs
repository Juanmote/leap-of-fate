using UnityEngine;
using UnityEngine.SceneManagement;

// Leap of Fate (APK genérica): escena de arranque vacía, lo único que va dentro de la APK.
// Carga la primera escena real del juego (LOADSCENE), que está en la OBB generada con la copia del usuario.
public class LoFBoot : MonoBehaviour
{
	private void Start()
	{
		SceneManager.LoadScene("LOADSCENE");
	}
}
